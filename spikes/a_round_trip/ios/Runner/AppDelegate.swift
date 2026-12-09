import Flutter
import UIKit

// Throwaway spike: host call + event stream round trip, events produced off the main thread.
final class SpikeHost: SpikeHostApi {
  var sink: PigeonEventSink<Tick>?
  func echo(value: String) throws -> String { value }
  func startTicks(count: Int64, size: Int64) throws {
    DispatchQueue.global().async {
      for i in 0..<count {
        let bytes = (0..<Int(size)).map { UInt8(truncatingIfNeeded: $0 + Int(i)) }
        let tick = Tick(index: i, payload: FlutterStandardTypedData(bytes: Data(bytes)))
        DispatchQueue.main.async { self.sink?.success(tick) }
      }
      DispatchQueue.main.async { self.sink?.endOfStream() }
    }
  }
}

final class Ticks: TicksStreamHandler {
  let host: SpikeHost
  init(host: SpikeHost) { self.host = host }
  override func onListen(withArguments arguments: Any?, sink: PigeonEventSink<Tick>) { host.sink = sink }
  override func onCancel(withArguments arguments: Any?) { host.sink = nil }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let host = SpikeHost()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "Spike")!.messenger()
    SpikeHostApiSetup.setUp(binaryMessenger: messenger, api: host)
    TicksStreamHandler.register(with: messenger, streamHandler: Ticks(host: host))
  }
}
