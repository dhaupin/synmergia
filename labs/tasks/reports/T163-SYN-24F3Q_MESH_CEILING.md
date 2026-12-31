# T163-SYN-24F3Q -- PERF: the H2 mesh ceiling, raised on measurement

`test_perf_receipt` H2 read `meshes=1106 ceiling=1080` on `cairn`. The ceiling
was raised to 1240 (1106 + 12 %, matching the file's own headroom convention),
and the receipt comment now carries the measurements, because the first
attribution guess was wrong and the numbers say so:

| tree | seat reading | note |
|---|---|---|
| `25df7e34` (T107 seat) | **926** meshes, its own ceiling 950 | reproduces the comment already in the file |
| `2239daf3` (before #494) | **1105** | the content rows since T107 |
| `113a9de1` (#494, six sewn gliders) | **1106** | the gliders cost **1** mesh at this seat |

So #494 is not what moved the ceiling: the +179 arrived across the content
rows that landed between T107 and `2239daf3` -- T159 mounts, T159 notice
boards, T160 quartermasters, the mail posts (`4cb7c024`), T161 rider gear,
T161 rival standing. The comment names them, and it names #494 too, since it
is the most recent and adds one.

Every other counter sits inside its headroom at this seat, and one is nearly
spent: `materials 331 / 338 (98 %)`. The comment says so, so the next content
row gets a deliberate call on H5 instead of a surprise.

Measured: `test_perf_receipt` 15 passed / 0 failed, H2 `1105 <= 1240`.
