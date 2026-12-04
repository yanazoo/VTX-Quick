-- VTX_R4.lua  R4 5769 MHz
-- /SCRIPTS/FUNCTIONS/ に置き、スペシャルファンクション（Lua Script）で割り当てる

local BAND, CH = "R", 4

-- 全 VTX_xx スクリプトで 1 つの CRSF 通信エンジンを共有する。
-- crossfireTelemetryPop() は取り出すと消える共有キューなので、
-- 受信処理を 1 か所にまとめないとスクリプト同士で応答を奪い合ってしまう。
local E = VTXQ_ENGINE_V2
if not E then
  local MOD, HND, RAD = 0xEE, 0xEF, 0xEA
  local PING, DINFO, PENTRY, PREAD, PWRITE = 0x28, 0x29, 0x2B, 0x2C, 0x2D
  local T_PING, T_ENUM, T_WRITE, T_SEND = 30, 100, 15, 20  -- 10ms 単位
  local ENUM_RETRY, WRITE_RETRY, REQ_RETRY = 5, 3, 2
  local BV = { A = 1, B = 2, E = 3, F = 4, R = 5 }
  local S = { PING = 1, ENUM = 2, READY = 3, WBAND = 4, WCHAN = 5, WSEND = 6, WCONF = 7 }

  E = { s = S.PING, t = -1000, fc = 0, li = 0, cb = {}, ci = 0, er = 0, wr = 0,
        bopt = {}, bmin = 0, cmin = 0 }

  -- 送信バッファが埋まっていて送れなかったフレームは E.out に残し、次の tick で再送する
  local function push(c, d)
    E.t = getTime()
    if crossfireTelemetryPush and crossfireTelemetryPush(c, d) then
      E.out = nil
    else
      E.out = { c, d }
    end
  end
  local function pop() if crossfireTelemetryPop then return crossfireTelemetryPop() end end
  local function str(d, i)
    local s = ""
    while d[i] and d[i] ~= 0 do s = s .. string.char(d[i]); i = i + 1 end
    return s, i + 1
  end

  local function ping()
    E.s = S.PING
    push(PING, { 0x00, RAD })
  end

  local function readField(id)
    E.li = id; E.cb = {}; E.ci = 0; E.rem = nil
    push(PREAD, { MOD, HND, id, 0 })
  end

  local function write(id, val, ns)
    E.s = ns; E.wid = id; E.wval = val; E.wr = 0
    push(PWRITE, { MOD, HND, id, val })
  end

  local function nextField()
    if E.vf and E.bf and E.cf and E.sf then
      E.s = S.READY
    elseif E.li >= E.fc then
      E.s = S.PING; E.t = getTime()  -- VTX 項目が見つからない: 時間をおいて最初から
    else
      readField(E.li + 1)
    end
  end

  local function onDevice(d)
    if not d or #d < 3 or d[2] ~= MOD then return end
    local _, o = str(d, 3)
    E.fc = d[o + 12] or 0
    if E.fc == 0 then return end
    E.vf, E.bf, E.cf, E.sf = nil, nil, nil, nil
    E.bopt, E.bmin, E.cmin = {}, 0, 0
    E.s = S.ENUM; E.li = 0; E.er = 0
    nextField()
  end

  local function onField(id, d)
    if #d < 3 then return end
    local pa, ft = d[1], d[2] % 128
    local nm, i = str(d, 3)
    local opts = ""
    if ft == 9 then opts, i = str(d, i) end
    local mn = 0
    if ft <= 9 then mn = d[i + 1] or 0 end  -- value, min, max の順
    if ft == 11 and string.find(string.upper(nm), "VTX") then
      E.vf = id
    elseif E.vf and pa == E.vf then
      local n = string.lower(nm)
      if n == "band" then
        E.bf, E.bmin, E.bopt = id, mn, {}
        for o in string.gmatch(opts .. ";", "([^;]*);") do
          if o ~= "" then E.bopt[#E.bopt + 1] = o end
        end
      elseif n == "channel" then
        E.cf, E.cmin = id, mn
      elseif string.find(n, "send") then
        E.sf = id
      end
    end
  end

  local function onEntry(d)
    if #d < 5 or d[2] ~= MOD or d[3] ~= E.li then return end
    if E.rem and d[4] ~= E.rem - 1 then return end  -- 重複・順序違いのチャンクは捨てる
    E.rem = d[4]
    for i = 5, #d do E.cb[#E.cb + 1] = d[i] end
    if d[4] > 0 then
      if not E.vf then
        -- VTX フォルダ発見前は、複数チャンクに分かれた無関係な項目を読み飛ばす
        local ft = E.cb[2] and (E.cb[2] % 128) or 255
        local nm = str(E.cb, 3)
        if not (ft == 11 and string.find(string.upper(nm), "VTX")) then
          E.er = 0; nextField(); return
        end
      end
      E.ci = E.ci + 1
      push(PREAD, { MOD, HND, E.li, E.ci })
      return
    end
    onField(E.li, E.cb)
    E.er = 0
    nextField()
  end

  local function bandValue(b)
    for i, n in ipairs(E.bopt) do
      if n == b then return E.bmin + i - 1 end
    end
    return BV[b]
  end

  local function startWrite()
    local r = E.req
    E.req = nil
    local bv = bandValue(r.b)
    if not bv then return end
    E.cur = r
    write(E.bf, bv, S.WBAND)
  end

  -- 書き込み応答を受けたら次の手順へ
  local function step()
    if E.s == S.WBAND then write(E.cf, E.cmin + E.cur.c - 1, S.WCHAN)
    elseif E.s == S.WCHAN then write(E.sf, 1, S.WSEND)
    elseif E.s == S.WSEND then write(E.sf, 4, S.WCONF)
    elseif E.s == S.WCONF then E.cur = nil; E.s = S.READY
    end
  end

  local function onWriteTimeout()
    if E.s == S.WCONF then
      step()
    elseif E.wr < WRITE_RETRY then
      E.wr = E.wr + 1
      push(PWRITE, { MOD, HND, E.wid, E.wval })
    elseif E.s == S.WSEND or (E.cur.n or 0) >= REQ_RETRY then
      step()
    else
      -- バンド/チャンネルの書き込みが確認できないまま Send しない: 接続をやり直して再実行
      E.cur.n = (E.cur.n or 0) + 1
      E.req = E.req or E.cur
      E.cur = nil
      ping()
    end
  end

  function E.tick()
    if E.out and crossfireTelemetryPush and crossfireTelemetryPush(E.out[1], E.out[2]) then
      E.out = nil; E.t = getTime()
    end

    for _ = 1, 20 do
      local c, d = pop()
      if not c then break end
      if c == DINFO then
        if E.s == S.PING then onDevice(d) end
      elseif c == PENTRY and d then
        if E.s == S.ENUM then
          onEntry(d)
        elseif E.s >= S.WBAND and d[3] == E.wid then
          step()
        end
      end
    end

    if not E.out then
      local el = getTime() - E.t
      if E.s == S.PING then
        if el > T_PING then ping() end
      elseif E.s == S.ENUM then
        if el > T_ENUM then
          E.er = E.er + 1
          if E.er > ENUM_RETRY then ping() else readField(E.li) end
        end
      elseif E.s >= S.WBAND then
        if el > ((E.s <= S.WCHAN) and T_WRITE or T_SEND) then onWriteTimeout() end
      end
    end

    -- 書き込み要求は READY になり次第実行（書き込み中・列挙中の操作も捨てない。最後の操作が優先）
    if E.s == S.READY and E.req and not E.out then startWrite() end
  end

  function E.request(b, c)
    E.req = { b = b, c = c }
  end

  VTXQ_ENGINE_V2 = E
end

-- held: スイッチを押している間に何度 run() が呼ばれても要求は 1 回だけ
--       （1x / On どちらのモードでも動く）
local held = false

local function run()
  if not held then
    held = true
    E.request(BAND, CH)
  end
  E.tick()
end

local function background()
  held = false
  E.tick()
end

return { run = run, background = background }
