--!nonstrict
-- Provably fair RNG: SHA-256 на чистом Luau + нарезка хеша на 32-битные числа.
-- Схема как в исходной игре: hash = SHA256(serverSeed .. ":" .. clientSeed .. ":" .. nonce),
-- из хеша берутся 8 чисел: tonumber(hex[8i..8i+8], 16) / 2^32.
-- Модуль без Roblox API — проверяется юнит-тестами против эталонных векторов.

local Config = require(script.Parent.Config)

local bit32 = bit32
local band = bit32.band
local bxor = bit32.bxor
local rshift = bit32.rshift
local rrotate = bit32.rrotate
local TWO32 = 4294967296

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local INIT = {
	0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
	0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
}

local function toBytes(message)
	local bytes = table.create(#message)
	for index = 1, #message do
		bytes[index] = string.byte(message, index)
	end
	return bytes
end

local function bytesToHex(bytes)
	local parts = table.create(4)
	for index = 1, 4 do
		parts[index] = string.format("%02x", bytes[index])
	end
	return table.concat(parts)
end

local function wordToHex(word)
	return bytesToHex({
		math.floor(word / 16777216) % 256,
		math.floor(word / 65536) % 256,
		math.floor(word / 256) % 256,
		word % 256,
	})
end

local function sha256(message)
	local bytes = toBytes(message)
	local bitLength = #bytes * 8

	table.insert(bytes, 0x80)
	while (#bytes % 64) ~= 56 do
		table.insert(bytes, 0)
	end

	-- длина сообщения, 64 бита big-endian: сначала старшие 32 бита, потом младшие
	local high = math.floor(bitLength / TWO32)
	local low = bitLength % TWO32
	for shift = 24, 0, -8 do
		table.insert(bytes, math.floor(high / 2 ^ shift) % 256)
	end
	for shift = 24, 0, -8 do
		table.insert(bytes, math.floor(low / 2 ^ shift) % 256)
	end

	local h = { table.unpack(INIT) }
	local words = table.create(64)

	for chunk = 0, (#bytes / 64) - 1 do
		local base = chunk * 64
		for index = 1, 16 do
			local offset = base + (index - 1) * 4
			words[index] = bytes[offset + 1] * 16777216
				+ bytes[offset + 2] * 65536
				+ bytes[offset + 3] * 256
				+ bytes[offset + 4]
		end
		for index = 17, 64 do
			local w15 = words[index - 15]
			local w2 = words[index - 2]
			local s0 = bxor(rrotate(w15, 7), rrotate(w15, 18), rshift(w15, 3))
			local s1 = bxor(rrotate(w2, 17), rrotate(w2, 19), rshift(w2, 10))
			words[index] = (words[index - 16] + s0 + words[index - 7] + s1) % TWO32
		end

		local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]

		for index = 1, 64 do
			local s1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
			local ch = bxor(band(e, f), band(bit32.bnot(e), g))
			local temp1 = (hh + s1 + ch + K[index] + words[index]) % TWO32
			local s0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local temp2 = (s0 + maj) % TWO32

			hh = g
			g = f
			f = e
			e = (d + temp1) % TWO32
			d = c
			c = b
			b = a
			a = (temp1 + temp2) % TWO32
		end

		h[1] = (h[1] + a) % TWO32
		h[2] = (h[2] + b) % TWO32
		h[3] = (h[3] + c) % TWO32
		h[4] = (h[4] + d) % TWO32
		h[5] = (h[5] + e) % TWO32
		h[6] = (h[6] + f) % TWO32
		h[7] = (h[7] + g) % TWO32
		h[8] = (h[8] + hh) % TWO32
	end

	local out = table.create(8)
	for index = 1, 8 do
		out[index] = wordToHex(h[index])
	end
	return table.concat(out)
end

local FairRng = {}

FairRng.sha256 = sha256

-- Хеш раунда
function FairRng.rollHash(serverSeed, clientSeed, nonce)
	return sha256(tostring(serverSeed) .. ":" .. tostring(clientSeed) .. ":" .. tostring(nonce))
end

-- Одно 32-битное число из хеша (index с 0)
function FairRng.floatAt(hash, index)
	local chunk = string.sub(hash, index * 8 + 1, index * 8 + 8)
	local value = tonumber(chunk, 16)
	if not value then
		return 0
	end
	return math.floor(value) / TWO32
end

-- Все 8 чисел из одного хеша
function FairRng.floatsFromHash(hash)
	local out = table.create(Config.RollsPerHash)
	for index = 0, Config.RollsPerHash - 1 do
		out[index + 1] = FairRng.floatAt(hash, index)
	end
	return out
end

-- Следующие count чисел из цепочки сидов.
-- Возвращает { values = {..}, nextNonce = число }.
function FairRng.rolls(serverSeed, clientSeed, nonce, count)
	local values = table.create(count)
	local current = nonce
	while #values < count do
		local hash = FairRng.rollHash(serverSeed, clientSeed, current)
		current = current + 1
		for index = 0, Config.RollsPerHash - 1 do
			if #values >= count then
				break
			end
			table.insert(values, FairRng.floatAt(hash, index))
		end
	end
	return { values = values, nextNonce = current }
end

-- Байты -> hex строка (для генерации сидов)
function FairRng.hexFromBytes(bytes)
	local parts = table.create(#bytes)
	for index = 1, #bytes do
		parts[index] = string.format("%02x", bytes[index] % 256)
	end
	return table.concat(parts)
end

return FairRng
