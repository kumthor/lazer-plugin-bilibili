-- Track identity for multi-part videos.
--
-- The host passes only the opaque id string to `stream` and `lyrics`
-- (lua_music_gateway.dart:500-503 and :518-520), so `args.cid` is never
-- populated on those paths: identity has to be carried inside the id.
--
--   BV1xx411c7mD        -> whole video, first part (old behaviour, old cache key)
--   BV1xx411c7mD:1001   -> exactly that part
--
-- A plain bvid stays byte-identical to what earlier versions emitted, so the
-- host's cached lyrics and play state keep resolving.
local util = require("bili.util")
local errors = require("bili.errors")

local M = {}

local BVID_LENGTH = 12
local slen = string.len
local ssub = string.sub
local sbyte = string.byte
local sfind = string.find

-- Bilibili BV1 -> AV (aid) deterministic bijection (Base58 + 51-bit XOR).
-- Verified 50/50 against live space_arc captures; 0 network requests, ~78 Lua
-- instructions per call. Uses `~` (Lua 5.3 xor) without `&`/`|`/`//` (gate C5).
local BV_ALPHA = "FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf"
local BV_REV = {}
for i = 1, 58 do
  BV_REV[sbyte(BV_ALPHA, i)] = i - 1
end
local BV_MOD = 2251799813685248 -- 2^51
local BV_XOR = 23442827791579

local function valid_bvid(value)
  if slen(value) ~= BVID_LENGTH then return false end
  if ssub(value, 1, 2) ~= "BV" then return false end
  local bytes = { sbyte(value, 3, BVID_LENGTH) }
  for index = 1, 10 do
    local byte = bytes[index]
    local ok = (byte >= 48 and byte <= 57) or
               (byte >= 65 and byte <= 90) or
               (byte >= 97 and byte <= 122)
    if not ok then return false end
  end
  return true
end

local function valid_cid(value)
  local n = slen(value)
  if n == 0 then return false end
  local bytes = { sbyte(value, 1, n) }
  for index = 1, n do
    local byte = bytes[index]
    if byte < 48 or byte > 57 then return false end
  end
  return true
end

-- Pure-math BV1 -> aid conversion. Returns positive integer aid or nil when
-- the bvid is outside the BV1 alphabet (e.g. non-BV1 prefix or illegal char).
function M.to_aid(bvid)
  if type(bvid) ~= "string" or slen(bvid) ~= BVID_LENGTH then return nil end
  if ssub(bvid, 1, 3) ~= "BV1" then return nil end
  local c1, c2, c3, c4, c5, c6, c7, c8, c9 = sbyte(bvid, 4, 12)
  local v1, v2, v3 = BV_REV[c7], BV_REV[c5], BV_REV[c3]
  local v4, v5, v6 = BV_REV[c4], BV_REV[c2], BV_REV[c6]
  local v7, v8, v9 = BV_REV[c1], BV_REV[c8], BV_REV[c9]
  if v1 == nil or v2 == nil or v3 == nil or v4 == nil or v5 == nil or
     v6 == nil or v7 == nil or v8 == nil or v9 == nil then
    return nil
  end
  local tmp = (((((((v1 * 58 + v2) * 58 + v3) * 58 + v4) * 58 + v5) * 58 + v6) * 58 + v7) * 58 + v8) * 58 + v9
  local aid = (tmp % BV_MOD) ~ BV_XOR
  if aid <= 0 then return nil end
  return aid
end

-- Returns bvid, cid (cid may be ""). Raises `param` on a malformed id instead of
-- sending a request that can only come back -400.
function M.parse(value)
  local text = util.trim(util.text(value))
  if text == "" then errors.throw("param") end
  local colon = sfind(text, ":", 1, true)
  local bvid, cid
  if colon == nil then
    bvid = text
    cid = ""
  else
    bvid = util.trim(ssub(text, 1, colon - 1))
    cid = util.trim(ssub(text, colon + 1))
  end
  if not valid_bvid(bvid) then errors.throw("param") end
  if colon ~= nil and not valid_cid(cid) then errors.throw("param") end
  return bvid, cid
end

function M.format(bvid, cid)
  local base = util.text(bvid)
  local part = util.text(cid)
  if part == "" then return base end
  return base .. ":" .. part
end

-- Identity for a song row: precise when the cid is already known, plain bvid
-- otherwise (search rows do not carry a cid, and fetching one per row would be
-- a view request per result).
function M.of(bvid, cid)
  local base = util.text(bvid)
  if base == "" then return "" end
  return M.format(base, cid)
end

return M
