--!nonstrict
-- Проверка SHA-256 против эталонных векторов (посчитаны Python hashlib)
-- и нарезки хеша на числа (как в исходном JS).

return function(T)
	local FairRng = T.require("FairRng")

	T.test("sha256 пустой строки", function()
		T.eq(
			FairRng.sha256(""),
			"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
		)
	end)

	T.test("sha256 'abc'", function()
		T.eq(FairRng.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
	end)

	T.test("sha256 длинной строки", function()
		T.eq(
			FairRng.sha256("The quick brown fox jumps over the lazy dog"),
			"d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592"
		)
	end)

	T.test("sha256 ровно 64 байта (граница блока)", function()
		-- 64 байта = один блок + блок паддинга
		local message = string.rep("a", 64)
		T.eq(FairRng.sha256(message), "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb")
	end)

	T.test("rollHash: seed:client:nonce", function()
		T.eq(
			FairRng.rollHash("srv", "cli", 0),
			"f81e3f452beb0de4b25cf99b5fc45e6dd6d2e7709299060ddf2b3cbb1ba27ab9"
		)
	end)

	T.test("floatAt: срез хеша 8 hex", function()
		local hash = FairRng.rollHash("srv", "cli", 0)
		T.near(FairRng.floatAt(hash, 0), 0.969211534830, 1e-9)
		T.near(FairRng.floatAt(hash, 7), 0.107947988668, 1e-9)
		T.ok(FairRng.floatAt(hash, 0) >= 0 and FairRng.floatAt(hash, 0) < 1, "диапазон float")
	end)

	T.test("floatsFromHash: ровно 8 чисел", function()
		local hash = FairRng.rollHash("abcdef0123456789abcdef0123456789", "a1b2c3d4", 7)
		local floats = FairRng.floatsFromHash(hash)
		T.eq(#floats, 8)
		T.near(floats[1], 0.902657778701, 1e-9)
		T.near(floats[8], 0.593209469691, 1e-9)
	end)

	T.test("rolls: цепочка сидов и nextNonce", function()
		local result = FairRng.rolls("srv", "cli", 0, 10)
		T.eq(#result.values, 10)
		T.eq(result.nextNonce, 2) -- 8 чисел с nonce 0 + 2 с nonce 1
		T.near(result.values[1], 0.969211534830, 1e-9)
		local second = FairRng.rolls("srv", "cli", 1, 2)
		T.near(second.values[1], result.values[9], 1e-12)
		T.eq(second.nextNonce, 2)
	end)

	T.test("hexFromBytes", function()
		T.eq(FairRng.hexFromBytes({ 0, 15, 255, 16 }), "000fff10")
	end)
end
