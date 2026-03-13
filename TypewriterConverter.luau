type TypewriterConverter = {
    duration:        Input<number>,
    burstCount:      Input<number>,
    pauseMultiplier: Input<number>,
    wordPauseMult:   Input<number>,
    easeStrength:    Input<number>,

    targetText:  string,
    elapsed:     number,
    charDelays:  { number },
    cumulative:  { number },
    totalTime:   number,
    burstEnd:    number,
    context:     Context?,
}


local function utf8CharLen(s: string, i: number): number
    local byte = string.byte(s, i)
    if byte == nil then return 1 end
    if byte < 0x80 then return 1
    elseif byte < 0xE0 then return 2
    elseif byte < 0xF0 then return 3
    else return 4
    end
end

local function toChars(s: string): { string }
    local chars: { string } = {}
    local i = 1
    while i <= #s do
        local len = utf8CharLen(s, i)
        chars[#chars + 1] = string.sub(s, i, i + len - 1)
        i = i + len
    end
    return chars
end

local function substrChars(s: string, n: number): string
    if n <= 0 then return "" end
    local i = 1
    local count = 0
    while i <= #s do
        local len = utf8CharLen(s, i)
        count = count + 1
        if count >= n then
            return string.sub(s, 1, i + len - 1)
        end
        i = i + len
    end
    return s
end

local function buildSchedule(
    chars: { string },
    duration: number,
    burstCount: number,
    pauseMultiplier: number,
    wordPauseMult: number,
    easeStrength: number
): ({ number }, { number }, number, number)

    local n = #chars
    if n == 0 then
        return {}, {}, 0, 0
    end

    local SENTENCE: { [string]: boolean } = {
        ["."] = true, ["!"] = true, ["?"] = true,
    }
    local WORD_BREAK: { [string]: boolean } = {
        [" "] = true, ["\n"] = true, ["\t"] = true,
    }

    local MIN_BURST = 4
    local burst = math.min(math.max(math.max(math.floor(burstCount), MIN_BURST), 0), n - 1)

    local weights: { number } = {}
    local prevChar = ""

    for idx, ch in ipairs(chars) do
        local w: number

        if idx <= burst then
            w = 0.0
        else
            local nonBurstTotal = n - burst
            local pos = (idx - burst) / nonBurstTotal

            w = math.pow(pos, easeStrength)

            if SENTENCE[prevChar] then
                w = w * pauseMultiplier
            elseif WORD_BREAK[prevChar] then
                w = w * wordPauseMult
            end
        end

        weights[idx] = w
        prevChar = ch
    end

    local totalWeight = 0.0
    for _, w in ipairs(weights) do
        totalWeight = totalWeight + w
    end

    local delays: { number } = {}
    local cumulative: { number } = {}
    local acc = 0.0

    for idx, w in ipairs(weights) do
        local d = if totalWeight > 0 then (w / totalWeight) * duration else 0.0
        delays[idx] = d
        acc = acc + d
        cumulative[idx] = acc
    end

    return delays, cumulative, acc, burst
end

local function charsVisible(elapsed: number, cumulative: { number }, burst: number): number
    local n = #cumulative
    if n == 0 then return 0 end
    if elapsed <= 0 then return burst end

    local lo, hi = 1, n
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if cumulative[mid] < elapsed then
            lo = mid + 1
        else
            hi = mid
        end
    end

    if lo > n then return n end

    local tStart = if lo > 1 then cumulative[lo - 1] else 0.0
    local tEnd   = cumulative[lo]
    local span   = tEnd - tStart

    if span <= 0 then
        return lo
    end

    local frac = (elapsed - tStart) / span
    return (lo - 1) + frac   -- fractional char index (0-based count)
end

function init(self: TypewriterConverter, context: Context): boolean
    self.context = context
    return true
end

function convert(
    self: TypewriterConverter,
    input: DataValueString
): DataValueString

    local newTarget = input.value

    if newTarget ~= self.targetText then
        self.targetText = newTarget
        self.elapsed    = 0.0

        local chars = toChars(newTarget)
        self.charDelays, self.cumulative, self.totalTime, self.burstEnd =
            buildSchedule(
                chars,
                self.duration,
                self.burstCount,
                self.pauseMultiplier,
                self.wordPauseMult,
                self.easeStrength
            )
    end

    if self.elapsed < self.totalTime then
        if self.context then
            self.context:markNeedsUpdate()
        end
    end

    local visible: string
    if self.duration <= 0 or #self.cumulative == 0 or
       self.elapsed >= self.totalTime then
        visible = self.targetText
    else
        local count = math.floor(charsVisible(self.elapsed, self.cumulative, self.burstEnd))
        visible = substrChars(self.targetText, count)
    end

    local out = DataValue.string()
    out.value = visible
    return out
end

function advance(self: TypewriterConverter, seconds: number): boolean
    local isAnimating = self.totalTime == 0 or self.elapsed < self.totalTime

    if isAnimating then
        if self.totalTime > 0 then
            self.elapsed = math.min(self.elapsed + seconds, self.totalTime)
        end
        if self.context then
            self.context:markNeedsUpdate()
        end
        return true
    end

    return false
end

function reverseConvert(
    self: TypewriterConverter,
    input: DataValueString
): DataValueString
    return input
end


return function(): Converter<TypewriterConverter, DataValueString, DataValueString>
    return {
        duration        = 3.5,
        burstCount      = 3,
        pauseMultiplier = 5.0,
        wordPauseMult   = 1.8,
        easeStrength    = 2.5,

        targetText  = "",
        elapsed     = 0.0,
        charDelays  = {},
        cumulative  = {},
        totalTime   = 0.0,
        burstEnd    = 0,
        context     = nil,

        init           = init,
        convert        = convert,
        reverseConvert = reverseConvert,
        advance        = advance,
    }
end
