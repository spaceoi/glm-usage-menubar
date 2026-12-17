// 重置券状态模型 + 自动用券判定
// 纯 Foundation 逻辑，不依赖 AppKit，可单独编译跑单元测试（./test.sh）

import Foundation

/// /api/v1/coding-plan/reset/status 的 data 段
struct ResetStatus: Decodable {
    let fiveHourExpireAts: [Date]
    let weekExpireAts: [Date]
    let lastFiveHourUsedAt: Date?
    let lastWeekUsedAt: Date?
    /// 服务端当前时间。券是否「即将过期」以它为基准：本机时钟偏快时，
    /// 用本机时间会把 3 小时以后才到期的券误判成即将过期
    let serverTime: Date?

    init(fiveHour: [Date], week: [Date], lastFiveHour: Date?, lastWeek: Date?, serverTime: Date?) {
        fiveHourExpireAts = fiveHour
        weekExpireAts = week
        lastFiveHourUsedAt = lastFiveHour
        lastWeekUsedAt = lastWeek
        self.serverTime = serverTime
    }

    /// 最近一次用券时间（5 小时券或周券，两者都会重置 5 小时窗口）
    var lastResetUsedAt: Date? {
        [lastFiveHourUsedAt, lastWeekUsedAt].compactMap { $0 }.max()
    }
}

struct ResetStatusEnvelope: Decodable {
    struct Voucher: Decodable { let expire_at: Double }
    struct History: Decodable { let used_at: Double }
    struct Payload: Decodable {
        let available_five_hour_resets: [Voucher]?
        let available_week_resets: [Voucher]?
        let latest_five_hour_reset_history: History?
        let latest_week_reset_history: History?
        let server_time: Double?
    }
    let code: Int
    let msg: String?
    let data: Payload?

    /// 接口时间戳单位不固定：expire_at 是毫秒 epoch，server_time 是秒 epoch。
    /// 按量级自适应——毫秒值直接当秒用会得到公元 5 万年的日期
    static func toDate(_ v: Double) -> Date {
        v > 1e12 ? Date(timeIntervalSince1970: v / 1000) : Date(timeIntervalSince1970: v)
    }

    var status: ResetStatus? {
        guard let d = data else { return nil }
        return ResetStatus(
            fiveHour: (d.available_five_hour_resets ?? []).map { Self.toDate($0.expire_at) },
            week: (d.available_week_resets ?? []).map { Self.toDate($0.expire_at) },
            lastFiveHour: d.latest_five_hour_reset_history.map { Self.toDate($0.used_at) },
            lastWeek: d.latest_week_reset_history.map { Self.toDate($0.used_at) },
            serverTime: d.server_time.map { Self.toDate($0) }
        )
    }
}

/// 自动用券判定：只动用 5 小时重置券，周重置券永不自动使用。
/// reset/use 接口不接收券 ID、由服务端选择扣哪张（ZCode 客户端的确认文案
/// 以最早到期的券为准），所以这里以「最早到期的券」判断是否即将过期——
/// 最早的那张都在窗口之外，就不会有任何券被误用。
enum AutoResetPolicy {
    static let defaultExpiringHours = 3
    /// 到期时间须落在 (now + 余量, now + 窗口 − 余量]。上沿余量吸收请求往返与服务端时间粒度，
    /// 保证不会用掉窗口之外（更晚到期）的券；下沿余量把马上要过期的券视为已失效——
    /// 请求往返期间一旦过期，服务端会改扣下一张最早的，可能是很晚到期的券
    static let safetyMargin: TimeInterval = 60
    /// 刚用过券（手动或其他客户端）后的冷却：配额接口可能尚未反映重置，
    /// 避免基于滞后的旧数据连扣两张
    static let recentUseCooldown: TimeInterval = 300
    /// 两次自动用券之间的最小间隔。按窗口去重依赖 nextResetTime 稳定，
    /// 一旦接口滞后或窗口标识抖动，这道闸保证最坏情况也只是十分钟一张，绝不会密集连扣
    static let minimumAttemptInterval: TimeInterval = 600

    enum Decision: Equatable {
        /// 剩余不低于阈值
        case quotaNotLow
        /// 刚用过重置券，配额数据可能滞后
        case recentlyUsed
        /// 没有仍在有效期内的 5 小时重置券（含即将在余量内过期的）
        case noVoucher
        /// 最早到期的券也在窗口之外（即没有任何券在窗口内）
        case noneExpiringSoon(earliest: Date)
        /// 用掉最早到期的那张
        case use(expiry: Date)
    }

    static func decide(remainingPercent: Int, thresholdPercent: Int, expiringHours: Int,
                       fiveHourExpiries: [Date], lastResetUsedAt: Date?, now: Date) -> Decision {
        guard remainingPercent < thresholdPercent else { return .quotaNotLow }
        // usedAt 落在未来（时钟误差）同样视为刚用过：timeIntervalSince 为负也小于冷却期
        if let usedAt = lastResetUsedAt, now.timeIntervalSince(usedAt) < recentUseCooldown {
            return .recentlyUsed
        }
        let usable = fiveHourExpiries.filter { $0.timeIntervalSince(now) > safetyMargin }
        guard let earliest = usable.min() else { return .noVoucher }
        let window = TimeInterval(expiringHours * 3600) - safetyMargin
        guard earliest.timeIntervalSince(now) <= window else { return .noneExpiringSoon(earliest: earliest) }
        return .use(expiry: earliest)
    }
}
