import Foundation

/// The route from this phone back to itself.
///
/// This fork has no packet-tunnel extension. Mobile Dive needs a VPN that
/// already returns `10.7.0.1` to this iPhone (for example Shadowrocket with
/// Include Route `10.7.0.1/32`, or WireGuard with EMP). It never changes or
/// stops that VPN.
@MainActor final class RecoveryTunnel {
    enum Launch {case app, control(allowSwitch:Bool)}

    /// True while another app's VPN carries the loopback route.
    private(set) var shared=false
    /// Kept for the report. Nothing is displaced any more.
    private(set) var displaced=false

    private var loopback: Task<Bool,Never>?

    /// After the picker is approved, test whether the running VPN returns
    /// `10.7.0.1` to this phone while ScreenCaptureKit gets its first samples.
    func checkExistingRoute() {
        guard loopback == nil, LoopbackProbe.hasVPN() else {return}
        loopback=Task {await LoopbackProbe.returns()}
    }

    func start(service:UInt16=FlightPort.usual,launch:Launch = .app) async throws {
        shared=false
        guard LoopbackProbe.hasVPN() else {
            loopback?.cancel();loopback=nil
            throw FlightFault.vpnNeeded
        }
        let returns:Bool
        if let loopback {returns=await loopback.value}
        else {returns=await LoopbackProbe.returns()}
        loopback=nil
        try Task.checkCancellation()
        guard returns else {throw FlightFault.vpnNeeded}
        shared=true
    }

    var connected:Bool {shared}
    func progress() async -> Int {shared ? -4 : -1}
    func follow(_ port:UInt16) async {}
    func search(_ on:Bool) async {}
    func requestStop() {}
    /// Closing never stops the owner's VPN.
    func close() async ->Bool {loopback?.cancel();loopback=nil;shared=false;return true}
    func remove() async throws {}
}
