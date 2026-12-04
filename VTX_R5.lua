-- VTX_R5.lua  R5 5806 MHz
-- /SCRIPTS/FUNCTIONS/ に置き、スペシャルファンクション（Lua Script）で割り当てる

local BAND, CH = "R", 5

-- 全 VTX_xx スクリプトで 1 つの CRSF 通信エンジンを共有する。
-- crossfireTelemetryPop() は取り出すと消える共有キューなので、
-- 受信処理を 1 か所にまとめないとスクリプト同士で応答を奪い合ってしまう。
local E = VTXQ_ENGINE_V3
if not E then
  local MOD, HND, RAD = 0xEE, 0xEF, 0xEA
  local PING, DINFO, PENTRY, PREAD, PWRITE = 0x28, 0x29, 0x2B, 0x2C, 0x2D
  -- 10ms 単位。T_READ は公式 elrsV3.lua と同じ 0.5 秒
  local T_PING, T_READ, T_GAP, T_SEND = 30, 50, 5, 20
  local READ_RETRY, SEND_RETRY, REQ_RETRY = 5, 3, 3
  local BV = { A = 1, B = 2, E = 3, F = 4, R = 5 }
  local S = { PING = 1, ENUM = 2, READY = 3, WBAND = 4, WCHAN = 5, VBAND = 6, VCHAN = 7, WSEND = 8 }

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
    E.s = ns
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

  -- 項目データ: parent, type, name\0, [options\0 (TEXT_SELECTION)], value, min, max, ...
  local function fieldValue(d)
    local ft = d[2] % 128
    local _, i = str(d, 3)
    if ft == 9 then _, i = str(d, i) end
    return d[i], d[i + 1]
  end

  local function onField(id, d)
    local pa, ft = d[1], d[2] % 128
    local nm = str(d, 3)
    -- VTX フォルダ名は "VTX Administrator" または "VTX Admin (R:2:1)" のような動的名
    if ft == 11 and string.find(string.upper(nm), "VTX") then
      E.vf = id
    elseif E.vf and pa == E.vf then
      local n = string.lower(nm)
      if n == "band" and ft == 9 then
        local _, i = str(d, 3)
        local opts = str(d, i)
        local _, mn = fieldValue(d)
        E.bf, E.bmin, E.bopt = id, mn or 0, {}
        for o in string.gmatch(opts .. ";", "([^;]*);") do
          if o ~= "" then E.bopt[#E.bopt + 1] = o end
        end
      elseif n == "channel" and ft <= 9 then
        local _, mn = fieldValue(d)
        E.cf, E.cmin = id, mn or 0
      elseif string.find(n, "send") and ft == 13 then
        E.sf = id
      end
    end
  end

  local function bandValue(b)
    for i, n in ipairs(E.bopt) do
      if n == b then return E.bmin + i - 1 end
    end
    return BV[b]
  end

  local function startWrite()
    E.cur.bv = bandValue(E.cur.b)
    E.cur.cv = E.cmin + E.cur.c - 1
    write(E.bf, E.cur.bv, S.WBAND)
  end

  -- 書き戻し確認に失敗したら書き込みからやり直す。何度も失敗したら接続をやり直して再実行
  local function retryWrite()
    E.cur.n = (E.cur.n or 0) + 1
    if E.cur.n < REQ_RETRY then
      startWrite()
    else
      if E.cur.n == REQ_RETRY then E.req = E.req or E.cur end
      E.cur = nil
      ping()
    end
  end

  -- 読み込んだ項目データ（全チャンク）を受け取ったとき
  local function onComplete(d)
    E.er = 0
    if #d < 3 then
      if E.s == S.ENUM then nextField() else retryWrite() end
    elseif E.s == S.ENUM then
      onField(E.li, d); nextField()
    elseif E.s == S.VBAND then
      if fieldValue(d) == E.cur.bv then E.s = S.VCHAN; readField(E.cf) else retryWrite() end
    elseif E.s == S.VCHAN then
      if fieldValue(d) == E.cur.cv then E.wr = 0; write(E.sf, 1, S.WSEND) else retryWrite() end
    end
  end

  local function onEntry(d)
    if #d < 5 or d[2] ~= MOD or d[3] ~= E.li then return end
    if E.rem and d[4] ~= E.rem - 1 then return end  -- 重複・順序違いのチャンクは捨てる
    E.rem = d[4]
    for i = 5, #d do E.cb[#E.cb + 1] = d[i] end
    if d[4] > 0 then
      if E.s == S.ENUM and not E.vf then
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
    onComplete(E.cb)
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
        if E.s == S.ENUM or E.s == S.VBAND or E.s == S.VCHAN then
          onEntry(d)
        elseif E.s == S.WSEND and d[3] == E.sf then
          E.cur = nil; E.s = S.READY  -- Send VTx の実行応答
        end
      end
    end

    if not E.out then
      local el = getTime() - E.t
      if E.s == S.PING then
        if el > T_PING then ping() end
      elseif E.s == S.ENUM or E.s == S.VBAND or E.s == S.VCHAN then
        if el > T_READ then
          E.er = E.er + 1
          if E.er <= READ_RETRY then readField(E.li)
          elseif E.s == S.ENUM then ping()
          else E.er = 0; retryWrite() end
        end
      elseif E.s == S.WBAND then
        -- ELRS は Band/Channel の書き込みに応答を返さないので、少し待って次へ
        if el > T_GAP then write(E.cf, E.cur.cv, S.WCHAN) end
      elseif E.s == S.WCHAN then
        if el > T_GAP then E.s = S.VBAND; E.er = 0; readField(E.bf) end
      elseif E.s == S.WSEND then
        if el > T_SEND then
          if E.wr < SEND_RETRY then E.wr = E.wr + 1; write(E.sf, 1, S.WSEND)
          else E.cur = nil; E.s = S.READY end
        end
      end
    end

    -- 書き込み要求は READY になり次第実行（書き込み中・列挙中の操作も捨てない。最後の操作が優先）
    if E.s == S.READY and E.req and not E.out then
      E.cur = E.req; E.req = nil
      startWrite()
    end
  end

  function E.request(b, c)
    E.req = { b = b, c = c }
  end

  VTXQ_ENGINE_V3 = E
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
