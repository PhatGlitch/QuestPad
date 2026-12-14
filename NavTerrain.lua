--------------------------------------------------------------------------------
-- QuestPad 3D Navmesh Terrain Engine (8-yard Directed Cliff & Slope Grid)
-- Decodes lazy-loaded zlib-compressed ADT navmesh tiles (NavTerrainEK.lua &
-- NavTerrainKal.lua) using Blizzard's native C_EncodingUtil, providing:
--   1. O(1) cell walkability, water, and 8-direction cliff/slope queries
--   2. Exact directed IsWalkableLine() terrain line-of-sight checks
--   3. Fast bounded 8-dir A* (FindLocalPath) with cliff-safe string-pulling
--
-- Derived from cjber/shortest-path-forever (GPL-3.0-or-later) & TrinityCore
-- (GPL-2.0) navmesh baked from WoW: Forever 1.60.1.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local NavTerrain = {}
ns.NavTerrain = NavTerrain

--------------------------------------------------------------------------------
-- Constants & Bit Helpers (Pure Lua 5.1 + WoW Native bit.band)
--------------------------------------------------------------------------------
local TILE_YARDS   = 1600.0 / 3.0
local MAX_CACHE    = 48    -- 48 decoded ADT tiles (~240 KB total string memory)
local WATER_OFFSET = 4489  -- 67 * 67 bytes of directed 8-bit moves masks

-- Direction order matches NavTerrainData: +x, -x, +y, -y, +x+y, +x-y, -x+y, -x-y
local DIR_DX   = { [0] = 1, -1, 0,  0,  1,  1, -1, -1 }
local DIR_DY   = { [0] = 0,  0, 1, -1,  1, -1,  1, -1 }
local DIR_COST = { [0] = 1.0, 1.0, 1.0, 1.0, 1.41421356, 1.41421356, 1.41421356, 1.41421356 }
local DIR_BIT  = { [0] = 1, 2, 4, 8, 16, 32, 64, 128 }

-- Lookup table: (dx + 1) * 3 + (dy + 1) -> direction bit index 0..7
local STEP_TO_DIR = {
    [0] = 7, -- (-1, -1)
    [1] = 1, -- (-1,  0)
    [2] = 6, -- (-1, +1)
    [3] = 3, -- ( 0, -1)
    [5] = 2, -- ( 0, +1)
    [6] = 5, -- (+1, -1)
    [7] = 0, -- (+1,  0)
    [8] = 4, -- (+1, +1)
}

local byte = string.byte
local floor = math.floor
local abs = math.abs
local sqrt = math.sqrt
local band = (type(bit) == "table" and type(bit.band) == "function") and bit.band or nil

local function HasBit(mask, bitVal)
    if band then
        return band(mask, bitVal) ~= 0
    end
    return (floor(mask / bitVal) % 2) == 1
end

--------------------------------------------------------------------------------
-- Lazy Tile Decompression & LRU Cache
--------------------------------------------------------------------------------
local tileCache = {}     -- [cacheKey] = raw 5051-byte string or false
local tileUseTick = {}   -- [cacheKey] = monotonic access counter
local tileCacheCount = 0
local accessTick = 0
local mapMetaCache = {}  -- [contId] = { data, x0, y0, cs, C, nx, ny, maxGX, maxGY }

local stats = {
    totalDecodes = 0,
    cacheHits = 0,
    lineChecks = 0,
    astarCalls = 0,
    astarHits = 0,
}

local function CanDecompress()
    return C_EncodingUtil
        and type(C_EncodingUtil.DecodeBase64) == "function"
        and type(C_EncodingUtil.DecompressString) == "function"
        and Enum and Enum.CompressionMethod and Enum.CompressionMethod.Zlib ~= nil
end

local function GetMapMeta(contId)
    local meta = mapMetaCache[contId]
    if meta ~= nil then
        return meta or nil
    end
    local all = ns.NavTerrainData
    local d = all and all[contId] or nil
    if not d or not d.tiles or not CanDecompress() then
        mapMetaCache[contId] = false
        return nil
    end
    local C = d.cells or 67
    meta = {
        data = d,
        C = C,
        nx = d.nx,
        ny = d.ny,
        x0 = d.cx0 * TILE_YARDS,
        y0 = d.cy0 * TILE_YARDS,
        cs = TILE_YARDS / C,
        maxGX = d.nx * C - 1,
        maxGY = d.ny * C - 1,
    }
    mapMetaCache[contId] = meta
    return meta
end

function NavTerrain.IsAvailable(contId)
    if contId ~= nil then
        return GetMapMeta(contId) ~= nil
    end
    return (GetMapMeta(0) ~= nil) or (GetMapMeta(1) ~= nil)
end

local function EvictOldestTile()
    local oldestKey, oldestTick = nil, 1e18
    for k, t in pairs(tileUseTick) do
        if t < oldestTick then
            oldestTick = t
            oldestKey = k
        end
    end
    if oldestKey ~= nil then
        tileCache[oldestKey] = nil
        tileUseTick[oldestKey] = nil
        tileCacheCount = math.max(0, tileCacheCount - 1)
    end
end

local function GetDecodedTile(contId, meta, tileIdx)
    local cacheKey = contId * 100000 + tileIdx
    local cached = tileCache[cacheKey]
    if cached ~= nil then
        accessTick = accessTick + 1
        tileUseTick[cacheKey] = accessTick
        stats.cacheHits = stats.cacheHits + 1
        return cached or nil
    end

    local b64 = meta.data.tiles[tileIdx]
    if not b64 then
        return nil
    end

    local ok1, comp = pcall(C_EncodingUtil.DecodeBase64, b64)
    if not ok1 or type(comp) ~= "string" then
        tileCache[cacheKey] = false
        return nil
    end
    local ok2, raw = pcall(C_EncodingUtil.DecompressString, comp, Enum.CompressionMethod.Zlib)
    if not ok2 or type(raw) ~= "string" or #raw < WATER_OFFSET + 562 then
        tileCache[cacheKey] = false
        return nil
    end

    if tileCacheCount >= MAX_CACHE then
        EvictOldestTile()
    end
    accessTick = accessTick + 1
    tileCache[cacheKey] = raw
    tileUseTick[cacheKey] = accessTick
    tileCacheCount = tileCacheCount + 1
    stats.totalDecodes = stats.totalDecodes + 1
    return raw
end

--------------------------------------------------------------------------------
-- Cell Queries
--------------------------------------------------------------------------------
local function GetCellRaw(contId, meta, gx, gy)
    if gx < 0 or gy < 0 or gx > meta.maxGX or gy > meta.maxGY then
        return 0, false
    end
    local C = meta.C
    local cx = floor(gx / C)
    local cy = floor(gy / C)
    local tileIdx = cx * meta.ny + cy + 1
    local raw = GetDecodedTile(contId, meta, tileIdx)
    if not raw then
        return 0, false
    end
    local lx = gx - cx * C
    local ly = gy - cy * C
    local idx0 = lx * C + ly -- 0..4488
    local moves = byte(raw, idx0 + 1) or 0
    if moves == 0 then
        return 0, false
    end
    local wByte = byte(raw, WATER_OFFSET + floor(idx0 / 8) + 1) or 0
    local isWater = HasBit(wByte, DIR_BIT[idx0 % 8])
    return moves, isWater
end

function NavTerrain.WorldToCell(contId, wx, wy)
    local meta = GetMapMeta(contId)
    if not meta then return nil end
    return floor((wx - meta.x0) / meta.cs), floor((wy - meta.y0) / meta.cs)
end

function NavTerrain.CellToWorld(contId, gx, gy)
    local meta = GetMapMeta(contId)
    if not meta then return nil end
    return meta.x0 + (gx + 0.5) * meta.cs, meta.y0 + (gy + 0.5) * meta.cs
end

function NavTerrain.GetCell(contId, gx, gy)
    local meta = GetMapMeta(contId)
    if not meta then return 0, false end
    return GetCellRaw(contId, meta, gx, gy)
end

function NavTerrain.IsWalkablePoint(contId, wx, wy)
    local meta = GetMapMeta(contId)
    if not meta then return true end
    local gx = floor((wx - meta.x0) / meta.cs)
    local gy = floor((wy - meta.y0) / meta.cs)
    local moves = GetCellRaw(contId, meta, gx, gy)
    return moves > 0
end

local function SnapCell(contId, meta, gx, gy, maxR)
    local m0, w0 = GetCellRaw(contId, meta, gx, gy)
    if m0 > 0 then
        return gx, gy, w0
    end
    local lim = maxR or 3
    for r = 1, lim do
        local bestGx, bestGy, bestD2, bestW = nil, nil, 1e9, false
        for dx = -r, r do
            for dy = -r, r do
                if abs(dx) == r or abs(dy) == r then
                    local m, w = GetCellRaw(contId, meta, gx + dx, gy + dy)
                    if m > 0 then
                        local d2 = dx * dx + dy * dy
                        -- Prefer dry walkable ground over water at equal distance
                        local score = d2 + (w and 0.5 or 0)
                        if score < bestD2 then
                            bestD2 = score
                            bestGx, bestGy, bestW = gx + dx, gy + dy, w
                        end
                    end
                end
            end
        end
        if bestGx then
            return bestGx, bestGy, bestW
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Exact Directed Terrain Line-of-Sight Check (Cell-by-Cell Supercover Stepper)
--------------------------------------------------------------------------------
local function IsWalkableCellLine(contId, meta, gx1, gy1, gx2, gy2, allowWater)
    stats.lineChecks = stats.lineChecks + 1
    if gx1 == gx2 and gy1 == gy2 then
        local m = GetCellRaw(contId, meta, gx1, gy1)
        return m > 0
    end

    local cx, cy = gx1, gy1
    local dxTotal = gx2 - gx1
    local dyTotal = gy2 - gy1
    local steps = math.max(abs(dxTotal), abs(dyTotal))
    if steps > 180 then
        return false
    end

    local fx, fy = gx1 + 0.5, gy1 + 0.5
    local stepX = dxTotal / steps
    local stepY = dyTotal / steps

    for s = 1, steps do
        fx = fx + stepX
        fy = fy + stepY
        local nx = floor(fx)
        local ny = floor(fy)
        if s == steps then
            nx, ny = gx2, gy2
        end
        while cx ~= nx or cy ~= ny do
            local sx = (nx > cx) and 1 or ((nx < cx) and -1 or 0)
            local sy = (ny > cy) and 1 or ((ny < cy) and -1 or 0)
            local moves, _ = GetCellRaw(contId, meta, cx, cy)
            if moves == 0 then
                return false
            end
            local dIdx = STEP_TO_DIR[(sx + 1) * 3 + (sy + 1)]
            if not dIdx or not HasBit(moves, DIR_BIT[dIdx]) then
                -- If a diagonal step isn't directly allowed, see if a 2-step orthogonal corner is open
                if sx ~= 0 and sy ~= 0 then
                    local dX = STEP_TO_DIR[(sx + 1) * 3 + 1]
                    local dY = STEP_TO_DIR[3 + (sy + 1)]
                    local okCorner = false
                    if dX and HasBit(moves, DIR_BIT[dX]) then
                        local mx, wx = GetCellRaw(contId, meta, cx + sx, cy)
                        if mx > 0 and (allowWater or not wx) and dY and HasBit(mx, DIR_BIT[dY]) then
                            okCorner = true
                        end
                    end
                    if not okCorner and dY and HasBit(moves, DIR_BIT[dY]) then
                        local my, wy = GetCellRaw(contId, meta, cx, cy + sy)
                        if my > 0 and (allowWater or not wy) and dX and HasBit(my, DIR_BIT[dX]) then
                            okCorner = true
                        end
                    end
                    if not okCorner then
                        return false
                    end
                else
                    return false
                end
            end
            cx = cx + sx
            cy = cy + sy
            local nm, nw = GetCellRaw(contId, meta, cx, cy)
            if nm == 0 or (nw and not allowWater) then
                return false
            end
        end
    end
    return true
end

function NavTerrain.IsWalkableLine(contId, x1, y1, x2, y2, allowWater)
    local meta = GetMapMeta(contId)
    if not meta then
        return true -- Graceful fallback if terrain data unavailable
    end
    local gx1 = floor((x1 - meta.x0) / meta.cs)
    local gy1 = floor((y1 - meta.y0) / meta.cs)
    local gx2 = floor((x2 - meta.x0) / meta.cs)
    local gy2 = floor((y2 - meta.y0) / meta.cs)

    -- Allow water traversal if either endpoint is already in water
    local m1, w1 = GetCellRaw(contId, meta, gx1, gy1)
    local m2, w2 = GetCellRaw(contId, meta, gx2, gy2)
    if m1 == 0 then
        local sgx, sgy, sw = SnapCell(contId, meta, gx1, gy1, 1)
        if not sgx then return false end
        gx1, gy1, w1 = sgx, sgy, sw
    end
    if m2 == 0 then
        local tgx, tgy, tw = SnapCell(contId, meta, gx2, gy2, 1)
        if not tgx then return false end
        gx2, gy2, w2 = tgx, tgy, tw
    end
    local waterOk = allowWater or w1 or w2
    return IsWalkableCellLine(contId, meta, gx1, gy1, gx2, gy2, waterOk)
end

--------------------------------------------------------------------------------
-- Cliff-Safe String-Pulling (Simplifies 8-yd Grid Steps Without Cutting Cliffs)
--------------------------------------------------------------------------------
local function StringPullCells(contId, meta, cellX, cellY, allowWater)
    local n = #cellX
    if n <= 2 then
        return cellX, cellY
    end
    local outX = { cellX[1] }
    local outY = { cellY[1] }
    local anchor = 1
    while anchor < n do
        local best = anchor + 1
        -- Binary / greedy lookahead up to 28 cells (~220 yd) ahead
        local hi = math.min(n, anchor + 28)
        for cand = hi, anchor + 2, -1 do
            if IsWalkableCellLine(contId, meta, cellX[anchor], cellY[anchor], cellX[cand], cellY[cand], allowWater) then
                best = cand
                break
            end
        end
        outX[#outX + 1] = cellX[best]
        outY[#outY + 1] = cellY[best]
        anchor = best
    end
    return outX, outY
end

--------------------------------------------------------------------------------
-- Bounded Local 8-Direction Directed A* on Real 3D Navmesh
-- Routes cleanly around unclimbable hills, cliff ledges, ridges, and rivers.
--------------------------------------------------------------------------------
local KEY_STRIDE = 4096

function NavTerrain.FindLocalPath(contId, x1, y1, x2, y2, opts)
    local meta = GetMapMeta(contId)
    if not meta then
        return nil
    end
    stats.astarCalls = stats.astarCalls + 1

    local maxExp = (opts and opts.maxExpansions) or 3500
    local swimPen = (opts and opts.swimPenalty) or 3.0
    local snapR = (opts and opts.snapRadius) or 3

    local rawGx1 = floor((x1 - meta.x0) / meta.cs)
    local rawGy1 = floor((y1 - meta.y0) / meta.cs)
    local rawGx2 = floor((x2 - meta.x0) / meta.cs)
    local rawGy2 = floor((y2 - meta.y0) / meta.cs)

    local sgx, sgy, startWet = SnapCell(contId, meta, rawGx1, rawGy1, snapR)
    local tgx, tgy, goalWet  = SnapCell(contId, meta, rawGx2, rawGy2, snapR)
    if not sgx or not tgx then
        return nil
    end

    -- Fast path: if straight walkable line is completely clear (and dry unless wet endpoint), return 2-point path in <0.02ms!
    local waterOk = startWet or goalWet or (opts and opts.allowWater)
    if IsWalkableCellLine(contId, meta, sgx, sgy, tgx, tgy, waterOk) then
        stats.astarHits = stats.astarHits + 1
        local d = sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        return { { x = x1, y = y1 }, { x = x2, y = y2 } }, d, 0
    end

    -- Bounding box around start & goal so A* never wanders off into the void on blocked targets
    local padCells = (opts and opts.padCells) or 48
    local minGX = math.max(0, math.min(sgx, tgx) - padCells)
    local maxGX = math.min(meta.maxGX, math.max(sgx, tgx) + padCells)
    local minGY = math.max(0, math.min(sgy, tgy) - padCells)
    local maxGY = math.min(meta.maxGY, math.max(sgy, tgy) + padCells)

    local startKey = sgx * KEY_STRIDE + sgy
    local gScore = { [startKey] = 0.0 }
    local cameFrom = {}
    local closed = {}

    local heapK = { startKey }
    local heapF = { 0.0 }
    local heapSize = 1

    local function Octile(gx, gy)
        local dx = abs(tgx - gx)
        local dy = abs(tgy - gy)
        if dx > dy then
            return dx + 0.41421356 * dy
        end
        return dy + 0.41421356 * dx
    end

    heapF[1] = Octile(sgx, sgy)

    local function HeapPush(k, fVal)
        heapSize = heapSize + 1
        local i = heapSize
        heapK[i] = k
        heapF[i] = fVal
        while i > 1 do
            local p = floor(i * 0.5)
            if heapF[p] <= heapF[i] then break end
            heapK[p], heapK[i] = heapK[i], heapK[p]
            heapF[p], heapF[i] = heapF[i], heapF[p]
            i = p
        end
    end

    local function HeapPop()
        if heapSize == 0 then return nil end
        local top = heapK[1]
        heapK[1] = heapK[heapSize]
        heapF[1] = heapF[heapSize]
        heapK[heapSize] = nil
        heapF[heapSize] = nil
        heapSize = heapSize - 1
        local i = 1
        while true do
            local l = i * 2
            local r = l + 1
            local sm = i
            if l <= heapSize and heapF[l] < heapF[sm] then sm = l end
            if r <= heapSize and heapF[r] < heapF[sm] then sm = r end
            if sm == i then break end
            heapK[i], heapK[sm] = heapK[sm], heapK[i]
            heapF[i], heapF[sm] = heapF[sm], heapF[i]
            i = sm
        end
        return top
    end

    local expansions = 0
    local foundKey = nil

    while heapSize > 0 and expansions < maxExp do
        local u = HeapPop()
        if not closed[u] then
            closed[u] = true
            local ux = floor(u / KEY_STRIDE)
            local uy = u - ux * KEY_STRIDE
            if abs(ux - tgx) <= 1 and abs(uy - tgy) <= 1 then
                foundKey = u
                break
            end
            expansions = expansions + 1

            local uMoves = GetCellRaw(contId, meta, ux, uy)
            if uMoves > 0 then
                local gu = gScore[u]
                for d = 0, 7 do
                    if HasBit(uMoves, DIR_BIT[d]) then
                        local vx = ux + DIR_DX[d]
                        local vy = uy + DIR_DY[d]
                        if vx >= minGX and vx <= maxGX and vy >= minGY and vy <= maxGY then
                            local v = vx * KEY_STRIDE + vy
                            if not closed[v] then
                                local vMoves, vWater = GetCellRaw(contId, meta, vx, vy)
                                if vMoves > 0 then
                                    local stepCost = DIR_COST[d] * (vWater and swimPen or 1.0)
                                    local ng = gu + stepCost
                                    local prevG = gScore[v]
                                    if not prevG or ng < prevG then
                                        gScore[v] = ng
                                        cameFrom[v] = u
                                        HeapPush(v, ng + Octile(vx, vy))
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not foundKey then
        return nil
    end

    stats.astarHits = stats.astarHits + 1

    -- Reconstruct reversed cell chain
    local revX, revY = {}, {}
    local cur = foundKey
    local guard = 0
    while cur and guard < 4000 do
        guard = guard + 1
        local cx = floor(cur / KEY_STRIDE)
        local cy = cur - cx * KEY_STRIDE
        revX[#revX + 1] = cx
        revY[#revY + 1] = cy
        if cur == startKey then break end
        cur = cameFrom[cur]
    end

    local cellX, cellY = {}, {}
    for i = #revX, 1, -1 do
        cellX[#cellX + 1] = revX[i]
        cellY[#cellY + 1] = revY[i]
    end

    -- Simplify along cliff-safe straight segments
    local simpX, simpY = StringPullCells(contId, meta, cellX, cellY, waterOk)

    -- Convert to world coordinates, pinning exact start & end points
    local pts = { { x = x1, y = y1 } }
    local totalYd = 0
    for i = 2, #simpX - 1 do
        local wx = meta.x0 + (simpX[i] + 0.5) * meta.cs
        local wy = meta.y0 + (simpY[i] + 0.5) * meta.cs
        local prev = pts[#pts]
        local d = sqrt((wx - prev.x) ^ 2 + (wy - prev.y) ^ 2)
        if d >= 5.0 then
            pts[#pts + 1] = { x = wx, y = wy }
            totalYd = totalYd + d
        end
    end
    local prev = pts[#pts]
    local endD = sqrt((x2 - prev.x) ^ 2 + (y2 - prev.y) ^ 2)
    if endD >= 2.0 or #pts == 1 then
        pts[#pts + 1] = { x = x2, y = y2 }
        totalYd = totalYd + endD
    else
        pts[#pts] = { x = x2, y = y2 }
    end

    return pts, totalYd, expansions
end

function NavTerrain.GetStats()
    return {
        available = NavTerrain.IsAvailable(),
        ek = GetMapMeta(0) ~= nil,
        kal = GetMapMeta(1) ~= nil,
        zeph = GetMapMeta(2991) ~= nil,
        cachedTiles = tileCacheCount,
        totalDecodes = stats.totalDecodes,
        cacheHits = stats.cacheHits,
        lineChecks = stats.lineChecks,
        astarCalls = stats.astarCalls,
        astarHits = stats.astarHits,
    }
end
