// 自动用券判定的单元测试（./test.sh 运行）
// 纯可执行文件 + 手写断言：项目零依赖，不引入测试框架

import Foundation

var failures = 0
var total = 0

func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    total += 1
    if !condition() {
        failures += 1
        print("  ✗ \(name)")
    }
}

func hours(_ h: Double) -> TimeInterval { h * 3600 }

// 固定基准时间：2026-12-17 11:01:34 UTC（与线上 server_time 样例一致）
let now = Date(timeIntervalSince1970: 1_797_505_294)
func after(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }

/// 默认参数下的判定快捷方式
func decide(remaining: Int = 2, expiries: [Date], lastUsed: Date? = nil,
            threshold: Int = 3, expiringHours: Int = 3, at reference: Date? = nil) -> AutoResetPolicy.Decision {
    AutoResetPolicy.decide(
        remainingPercent: remaining, thresholdPercent: threshold, expiringHours: expiringHours,
        fiveHourExpiries: expiries, lastResetUsedAt: lastUsed, now: reference ?? now
    )
}

// MARK: 额度阈值

print("额度阈值")
check("剩余 == 阈值 不触发", decide(remaining: 3, expiries: [after(hours(2))]) == .quotaNotLow)
check("剩余 > 阈值 不触发", decide(remaining: 50, expiries: [after(hours(2))]) == .quotaNotLow)
check("剩余 = 阈值 - 1 触发", decide(remaining: 2, expiries: [after(hours(2))]) == .use(expiry: after(hours(2))))
check("剩余 0% 触发", decide(remaining: 0, expiries: [after(hours(2))]) == .use(expiry: after(hours(2))))
check("阈值 5 时剩余 4 触发",
      decide(remaining: 4, expiries: [after(hours(2))], threshold: 5) == .use(expiry: after(hours(2))))

// MARK: 3 小时窗口边界（核心：绝不能用掉 3 小时以后才到期的券）

print("3 小时窗口边界")
check("恰好 3 小时到期 → 不用",
      decide(expiries: [after(hours(3))]) == .noneExpiringSoon(earliest: after(hours(3))))
check("3 小时 + 1 秒到期 → 不用",
      decide(expiries: [after(hours(3) + 1)]) == .noneExpiringSoon(earliest: after(hours(3) + 1)))
check("3 小时 + 1 分钟到期 → 不用",
      decide(expiries: [after(hours(3) + 60)]) == .noneExpiringSoon(earliest: after(hours(3) + 60)))
check("5 小时到期 → 不用",
      decide(expiries: [after(hours(5))]) == .noneExpiringSoon(earliest: after(hours(5))))
check("17 天到期 → 不用",
      decide(expiries: [after(hours(413))]) == .noneExpiringSoon(earliest: after(hours(413))))
// 余量 60 秒：窗口上沿是 3h - 60s
check("3 小时 - 30 秒到期 → 不用（余量内）",
      decide(expiries: [after(hours(3) - 30)]) == .noneExpiringSoon(earliest: after(hours(3) - 30)))
check("恰好 3h - 60s（窗口上沿）→ 用",
      decide(expiries: [after(hours(3) - 60)]) == .use(expiry: after(hours(3) - 60)))
check("3h - 61s → 用", decide(expiries: [after(hours(3) - 61)]) == .use(expiry: after(hours(3) - 61)))
check("3h - 90s → 用", decide(expiries: [after(hours(3) - 90)]) == .use(expiry: after(hours(3) - 90)))
check("2 小时到期 → 用", decide(expiries: [after(hours(2))]) == .use(expiry: after(hours(2))))
check("2 分钟后到期 → 用", decide(expiries: [after(120)]) == .use(expiry: after(120)))
check("1 秒后到期 → 不用（下沿余量内，视为已失效）", decide(expiries: [after(1)]) == .noVoucher)

// 全区间扫描：(-1h, 8h) 每 7 秒一个到期时间，逐点核对
let window = hours(3) - AutoResetPolicy.safetyMargin
var sweepFailures: [String] = []
var offset: TimeInterval = -hours(1)
while offset <= hours(8) {
    let expiry = after(offset)
    let decision = decide(expiries: [expiry])
    let expectedUse = offset > AutoResetPolicy.safetyMargin && offset <= window
    let actualUse: Bool
    if case .use = decision { actualUse = true } else { actualUse = false }
    if actualUse != expectedUse {
        sweepFailures.append("偏差 \(offset)s：期望用=\(expectedUse) 实际=\(decision)")
    }
    offset += 7
}
for line in sweepFailures { print("    \(line)") }
check("(-1h, 8h) 每 7 秒扫描全部符合预期", sweepFailures.isEmpty)

// MARK: 过期券

print("过期券")
check("已过期 1 秒 → 无可用券", decide(expiries: [after(-1)]) == .noVoucher)
check("恰好此刻到期视为已过期", decide(expiries: [now]) == .noVoucher)
check("过期券与有效券并存 → 只看有效的",
      decide(expiries: [after(-hours(2)), after(hours(1))]) == .use(expiry: after(hours(1))))
check("过期券 + 4 小时后的券 → 不用",
      decide(expiries: [after(-1), after(hours(4))]) == .noneExpiringSoon(earliest: after(hours(4))))
check("没有任何券", decide(expiries: []) == .noVoucher)

// MARK: 马上要过期的券视为已失效
// 请求往返期间一旦过期，服务端会改扣下一张最早的——可能是很晚到期的券

print("即将过期的券")
check("0.4 秒后到期 + 20 小时后到期的券 → 不用（否则服务端可能改扣 20 小时那张）",
      decide(expiries: [after(0.4), after(hours(20))]) == .noneExpiringSoon(earliest: after(hours(20))))
check("只有 0.4 秒后到期的一张 → 无可用券", decide(expiries: [after(0.4)]) == .noVoucher)
check("恰好 60 秒后到期 → 视为已失效", decide(expiries: [after(60)]) == .noVoucher)
check("61 秒后到期 → 用", decide(expiries: [after(61)]) == .use(expiry: after(61)))
check("30 秒后到期 + 2 小时后到期的券 → 用 2 小时那张（不是最早但已失效的不算）",
      decide(expiries: [after(30), after(hours(2))]) == .use(expiry: after(hours(2))))

// MARK: 多张券：以最早到期的为准

print("多张券")
check("最早的那张在窗口内 → 用最早的",
      decide(expiries: [after(hours(4)), after(hours(1))]) == .use(expiry: after(hours(1))))
check("最早的那张在窗口外 → 不用（哪怕还有更晚的）",
      decide(expiries: [after(hours(10)), after(hours(4))]) == .noneExpiringSoon(earliest: after(hours(4))))
check("乱序且最早在窗口内",
      decide(expiries: [after(hours(30)), after(hours(2)), after(hours(4))]) == .use(expiry: after(hours(2))))

// MARK: 周重置券永不自动使用

print("周重置券")
let weekOnly = ResetStatus(fiveHour: [], week: [after(60)], lastFiveHour: nil, lastWeek: nil, serverTime: now)
check("只有周券（1 分钟后到期）→ 不用", decide(expiries: weekOnly.fiveHourExpireAts) == .noVoucher)
let weekSoonFiveHourLate = ResetStatus(
    fiveHour: [after(hours(8))], week: [after(60)], lastFiveHour: nil, lastWeek: nil, serverTime: now
)
check("周券即将到期 + 5 小时券 8 小时后到期 → 不用",
      decide(expiries: weekSoonFiveHourLate.fiveHourExpireAts) == .noneExpiringSoon(earliest: after(hours(8))))

// MARK: 刚用过券的冷却

print("用券冷却")
check("4 分 59 秒前刚用过券 → 不再用", decide(expiries: [after(120)], lastUsed: after(-299)) == .recentlyUsed)
check("恰好 5 分钟前用过 → 解除冷却",
      decide(expiries: [after(120)], lastUsed: after(-300)) == .use(expiry: after(120)))
check("用券时间落在未来（时钟误差）→ 视为刚用过",
      decide(expiries: [after(120)], lastUsed: after(120)) == .recentlyUsed)
check("从未用过", decide(expiries: [after(120)], lastUsed: nil) == .use(expiry: after(120)))
check("额度不低时冷却不参与判定",
      decide(remaining: 30, expiries: [after(120)], lastUsed: after(-10)) == .quotaNotLow)

let bothUsed = ResetStatus(
    fiveHour: [], week: [], lastFiveHour: after(-hours(1)), lastWeek: after(-100), serverTime: now
)
check("lastResetUsedAt 取 5 小时券与周券中较晚的一次", bothUsed.lastResetUsedAt == after(-100))
let onlyFiveHour = ResetStatus(fiveHour: [], week: [], lastFiveHour: after(-100), lastWeek: nil, serverTime: now)
check("只有 5 小时券记录", onlyFiveHour.lastResetUsedAt == after(-100))
check("无记录时 lastResetUsedAt 为 nil",
      ResetStatus(fiveHour: [], week: [], lastFiveHour: nil, lastWeek: nil, serverTime: now).lastResetUsedAt == nil)

// MARK: 时间基准（decide 的 now 必须是服务端时间）

print("时间基准")
// 本机时钟比服务端快 2 小时：券实际 4 小时后到期，用本机时间会误判成 2 小时后到期而被误用
let fourHoursAway = ResetStatus(
    fiveHour: [after(hours(4))], week: [], lastFiveHour: nil, lastWeek: nil, serverTime: now
)
check("按 server_time 判定 → 不用 4 小时后到期的券",
      decide(expiries: fourHoursAway.fiveHourExpireAts, at: fourHoursAway.serverTime)
          == .noneExpiringSoon(earliest: after(hours(4))))
check("对照：同样的券若按快 2 小时的本机时间判定会被误判成可用（说明调用方必须用 server_time）",
      decide(expiries: fourHoursAway.fiveHourExpireAts, at: now.addingTimeInterval(hours(2)))
          == .use(expiry: after(hours(4))))
check("server_time 缺失时为 nil（调用方必须跳过自动用券）",
      ResetStatus(fiveHour: [], week: [], lastFiveHour: nil, lastWeek: nil, serverTime: nil).serverTime == nil)

// MARK: 响应解析

print("响应解析")
func parse(_ json: String) -> ResetStatus? {
    try? JSONDecoder().decode(ResetStatusEnvelope.self, from: Data(json.utf8)).status
}

// 线上真实响应形状：expire_at 毫秒、server_time 秒
let live = parse("""
{"code":0,"msg":"success","data":{
  "available_five_hour_resets":[{"expire_at":1798991999000}],
  "available_week_resets":[],
  "latest_five_hour_reset_history":{"used_at":1797469385000},
  "latest_week_reset_history":null,
  "has_unread_history":false,
  "server_time":1797505294}}
""")
check("expire_at 按毫秒解析（2027-01-03 15:59:59 UTC）",
      live?.fiveHourExpireAts == [Date(timeIntervalSince1970: 1_798_991_999)])
check("server_time 按秒解析", live?.serverTime == now)
check("used_at 按毫秒解析", live?.lastFiveHourUsedAt == Date(timeIntervalSince1970: 1_797_469_385))
check("周券为空、周记录为 nil", live?.weekExpireAts.isEmpty == true && live?.lastWeekUsedAt == nil)
let liveDecision = live.flatMap { status in
    status.serverTime.map {
        AutoResetPolicy.decide(
            remainingPercent: 2, thresholdPercent: 3, expiringHours: 3,
            fiveHourExpiries: status.fiveHourExpireAts, lastResetUsedAt: status.lastResetUsedAt, now: $0
        )
    }
}
check("线上样例（券 413 小时后到期、10 小时前用过券）→ 不自动用券",
      liveDecision == .noneExpiringSoon(earliest: Date(timeIntervalSince1970: 1_798_991_999)))

let secondsUnit = parse("""
{"code":0,"data":{"available_five_hour_resets":[{"expire_at":\(Int(now.timeIntervalSince1970 + 3600))}],
"available_week_resets":[],"latest_five_hour_reset_history":null,"latest_week_reset_history":null}}
""")
check("expire_at 为秒时也能解析", secondsUnit?.fiveHourExpireAts == [after(hours(1))])
check("无 server_time 字段 → nil", secondsUnit?.serverTime == nil)
check("data 为 null → status 为 nil", parse(#"{"code":0,"data":null}"#) == nil)

print("\n\(total - failures)/\(total) 通过")
exit(failures == 0 ? 0 : 1)
