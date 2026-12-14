-- Bili WBI request signing, ported from BiliMusic's bilibili_creators.rs.
--
-- No `%` pattern classes and no capture groups: the salt filename is extracted
-- with plain find/sub byte scans. Verified live: saltLen=32, code=0 for both
-- CJK keywords and punctuation-laden queries.
local http = require("bili.http")
local errors = require("bili.errors")
local store = require("bili.store")

local M = {}

local MIX = {
  46,47,18,2,53,8,23,32,15,50,10,31,58,3,45,35,27,43,5,49,33,9,42,19,29,28,14,39,12,38,41,13,
  37,48,7,16,24,55,40,61,26,17,0,1,60,51,30,4,22,25,54,21,56,59,6,63,57,62,11,36,20,34,44,52,
}

-- The salt is derived from the two nav keys. It is stable for days, but not
-- forever: Bili rotates wbi_img, and a stale salt yields -403 on every signed
-- endpoint with no other symptom. 30 minutes in memory and 6 hours persisted
-- avoids redundant nav calls on cold start / VM rebuild, while -403 invalidates
-- and refreshes immediately.
local SALT_TTL_MS = 30 * 60 * 1000
local PERSIST_TTL_MS = 6 * 60 * 60 * 1000
local SALT_STORAGE_KEY = "wbi_salt_v1"
local SALT_LENGTH = 32

local sfind = string.find
local sgsub = string.gsub
local ssub = string.sub
local slen = string.len

local salt = nil
local salt_at = 0

local function load_persisted_salt()
  local raw = host.storage_get(SALT_STORAGE_KEY)
  if type(raw) ~= "string" then return nil, 0 end
  local sep = sfind(raw, ":", 1, true)
  if sep == nil then return nil, 0 end
  local saved = ssub(raw, 1, sep - 1)
  local at = tonumber(ssub(raw, sep + 1)) or 0
  if slen(saved) ~= SALT_LENGTH or at <= 0 then return nil, 0 end
  if host.now() - at >= PERSIST_TTL_MS then return nil, 0 end
  return saved, at
end

local function save_salt(value, now)
  salt = value
  salt_at = now
  host.storage_set(SALT_STORAGE_KEY, value .. ":" .. tostring(math.floor(now)))
end

-- wbi excludes `!'()*` from the encoded query, then percent-encodes the rest.
-- Fast path: skip regex when none of the 5 characters are present.
local function encode(value)
  local text = tostring(value)
  if sfind(text, "!", 1, true) ~= nil or sfind(text, "'", 1, true) ~= nil or
     sfind(text, "(", 1, true) ~= nil or sfind(text, ")", 1, true) ~= nil or
     sfind(text, "*", 1, true) ~= nil then
    text = sgsub(text, "[!'()*]", "")
  end
  return host.url_encode(text)
end

local function basename(url)
  local cut = sfind(url, "?", 1, true)
  if cut ~= nil then url = ssub(url, 1, cut - 1) end
  local slash = 0
  local pos = 1
  while true do
    local next_slash = sfind(url, "/", pos, true)
    if next_slash == nil then break end
    slash = next_slash
    pos = next_slash + 1
  end
  local name = ssub(url, slash + 1)
  local dot = sfind(name, ".", 1, true)
  if dot ~= nil then name = ssub(name, 1, dot - 1) end
  return name
end

local function salt_from_nav(body)
  local wbi = type(body) == "table" and type(body.data) == "table" and body.data.wbi_img
  if type(wbi) ~= "table" then return nil end
  if type(wbi.img_url) ~= "string" or type(wbi.sub_url) ~= "string" then return nil end
  local key = basename(wbi.img_url) .. basename(wbi.sub_url)
  if slen(key) < 64 then return nil end
  local out = {}
  for index = 1, SALT_LENGTH do
    local at = MIX[index] + 1
    out[index] = ssub(key, at, at)
  end
  local value = table.concat(out)
  if slen(value) ~= SALT_LENGTH then return nil end
  return value
end

-- Reuse a nav response already fetched by auth.session() so cold start does not
-- call /x/web-interface/nav twice.
function M.seed_from_nav(body)
  local value = salt_from_nav(body)
  if value ~= nil then
    save_salt(value, host.now())
  end
end

local function fetch_salt()
  -- nav returns -101 when anonymous; that is normal and still carries wbi_img.
  local body = http.get("/x/web-interface/nav", nil, { allow = { 0, -101 } })
  local value = salt_from_nav(body)
  if value == nil then errors.throw("transient") end
  return value
end

function M.get_salt()
  local now = host.now()
  if salt ~= nil and now - salt_at < SALT_TTL_MS then return salt end
  if salt == nil then
    local saved, saved_at = load_persisted_salt()
    if saved ~= nil then
      salt = saved
      salt_at = saved_at
      return salt
    end
  end
  local fresh = fetch_salt()
  save_salt(fresh, host.now())
  return fresh
end

function M.invalidate()
  salt = nil
  salt_at = 0
  host.storage_set(SALT_STORAGE_KEY, nil)
end

store.on_cache_clear(M.invalidate)

-- Returns the signed query string (without a leading '?').
-- `params` is a flat table of scalar values. Every WBI endpoint expects a `wts`
-- timestamp in the signed string; /x/space/wbi/arc/search rejects the request
-- with HTTP 412 when it is missing.
--
-- `wts` is SECONDS. host.now() is epoch milliseconds, so it must be divided:
-- sending milliseconds produced a wts ~1000x in the future, which Bili accepts
-- for a while and then rejects as a replay.
function M.sign(params)
  local keys = {}
  for key in pairs(params) do keys[#keys + 1] = key end
  if params.wts == nil then
    params.wts = tostring(math.floor(host.now() / 1000))
    keys[#keys + 1] = "wts"
  end
  table.sort(keys)
  local parts = {}
  for index = 1, #keys do
    local key = keys[index]
    local value = params[key]
    if value ~= nil then
      parts[#parts + 1] = encode(key) .. "=" .. encode(value)
    end
  end
  local query = table.concat(parts, "&")
  local w_rid = host.crypto({ operation = "md5", text = query .. M.get_salt() })
  return query .. "&w_rid=" .. w_rid
end

-- A signed GET. `path` is an API path, `params` a flat table.
--
-- Retry matrix (T6 §3.2), applied by kind rather than "anything failed":
--
--   transient            -> refresh salt, retry ONCE (network blip, bad JSON,
--                           or a failure inside the signature itself: the salt
--                           is the only part that can go stale)
--   forbidden            -> refresh salt, retry ONCE (-403 is the one stable
--                           symptom of a rotated wbi_img)
--   ratelimit / auth     -> pass through untouched. Retrying a throttle adds
--                           to the throttle, and auth has nothing to do with
--                           signing; the old blanket retry doubled every
--                           request during risk control (D4 / probe D1).
--   anything else        -> pass through.
local RETRYABLE = { transient = true, forbidden = true }

local function attempt(path, params, options)
  local query = M.sign(params)
  local url = (options.base or http.API) .. path .. "?" .. query
  return http.request(url, options)
end

function M.get(path, params, options)
  options = options or {}
  local ok, result = pcall(attempt, path, params, options)
  if ok then return result end
  if not RETRYABLE[errors.kind_from(result)] then error(result, 0) end
  M.invalidate()
  return attempt(path, params, options)
end

return M
