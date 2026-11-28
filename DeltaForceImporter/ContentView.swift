import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

@main
struct DFImporterApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var pakPath = ""
    @State private var paksDir = ""
    @State private var log = ""
    @State private var showPicker = false
    @State private var busy = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("状态")) {
                    Text(paksDir.isEmpty ? "游戏目录：未检测" : "游戏目录：已找到")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(paksDir.isEmpty ? .secondary : .green)
                    if !paksDir.isEmpty {
                        Text(paksDir)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Text(pakPath.isEmpty ? "pak：未选择" : "pak：\((pakPath as NSString).lastPathComponent)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(pakPath.isEmpty ? .secondary : .blue)
                }

                Section {
                    Button("① 获取沙盒权限 + 检测游戏") { detect() }
                        .disabled(busy)
                    Button("② 选择 pak") { showPicker = true }
                        .disabled(busy)
                    Button("③ 一键导入（备份+替换+权限+验证）") { doImport() }
                        .disabled(busy || paksDir.isEmpty || pakPath.isEmpty)
                }

                Section(header: Text("日志")) {
                    ScrollView {
                        Text(log.isEmpty ? "(就绪)" : log)
                            .font(.system(size: 10, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 340)
                    Button("清空") { log = "" }
                }
            }
            .navigationTitle("三角洲 iOS 导入器")
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { r in
                if case .success(let urls) = r, let u = urls.first {
                    _ = u.startAccessingSecurityScopedResource()
                    let dst = "/var/mobile/DFImport_\(u.lastPathComponent)"
                    try? FileManager.default.removeItem(atPath: dst)
                    do {
                        try FileManager.default.copyItem(atPath: u.path, toPath: dst)
                        pakPath = dst
                        append("✓ 已加载 \((u.lastPathComponent))")
                    } catch { append("✗ 复制失败：\(error.localizedDescription)") }
                    u.stopAccessingSecurityScopedResource()
                }
            }
        }
    }

    func append(_ s: String) { DispatchQueue.main.async { log += s + "\n" } }

    // ① 获取沙盒扩展 + 找游戏
    func detect() {
        busy = true
        append("-- 获取沙盒权限 --")
        DispatchQueue.global().async {
            var e1: NSString?
            if !SEInit(&e1) {
                append("✗ exploit 初始化失败：\(e1 ?? "未知")")
                DispatchQueue.main.async { busy = false }; return
            }
            append("✓ exploit 符号已加载")

            // 先对 Bundle 根目录申请扩展
            var e2: NSString?
            let bundleRoot = "/private/var/containers/Bundle/Application"
            if SEGrantPath(bundleRoot, &e2) {
                append("✓ 已获得 \(bundleRoot) 访问权")
            } else {
                append("⚠ Bundle 扩展失败：\(e2 ?? "未知")")
            }

            // 找游戏
            var e3: NSString?
            if let d = SEResolvePaksDir(&e3) {
                DispatchQueue.main.async { paksDir = d }
                append("✓ 找到：\(d)")
                // 对 paks 目录再申请一次扩展
                var e4: NSString?
                if SEGrantPath(d, &e4) { append("✓ 已获得 paks 目录访问权") }
                else { append("⚠ paks 扩展失败：\(e4 ?? "未知")") }
            } else {
                append("✗ 未找到游戏：\(e3 ?? "未知")")
            }
            DispatchQueue.main.async { busy = false }
        }
    }

    func target() -> String { "\(paksDir)/pak-0-1-pakchunk31-iosclient.pak" }

    func md5(_ p: String) -> String? {
        guard let d = FileManager.default.contents(atPath: p) else { return nil }
        return Insecure.MD5.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }

    // ③ 一键导入
    func doImport() {
        busy = true
        append("-- 开始导入 --")
        DispatchQueue.global().async {
            let fm = FileManager.default
            let tgt = target()

            guard let srcMd5 = md5(pakPath) else { append("✗ 读不到源 pak"); DispatchQueue.main.async { busy = false }; return }
            append("源 md5：\(srcMd5)")

            // 对目标文件申请扩展
            var e: NSString?
            if SEGrantPath((tgt as NSString).deletingLastPathComponent, &e) {
                append("✓ 目标目录扩展成功")
            } else {
                append("⚠ 目标目录扩展失败：\(e ?? "未知")")
            }

            // 备份
            let ts = Int(Date().timeIntervalSince1970)
            let bak = "\(tgt).bak_\(ts)"
            if fm.fileExists(atPath: tgt) {
                try? fm.removeItem(atPath: bak)
                if (try? fm.copyItem(atPath: tgt, toPath: bak)) != nil { append("✓ 已备份") }
                else { append("⚠ 备份失败（继续）") }
            }

            // 替换
            try? fm.removeItem(atPath: tgt)
            do {
                try fm.copyItem(atPath: pakPath, toPath: tgt)
                append("✓ 已写入")
            } catch {
                append("✗ 写入失败：\(error.localizedDescription)")
                DispatchQueue.main.async { busy = false }; return
            }

            // 权限（Bundle 内通常是 mobile/_installd，尽量 644）
            chmod(tgt, 0o644)
            append("✓ chmod 644")

            // 验证
            let dstMd5 = md5(tgt) ?? ""
            append("设备 md5：\(dstMd5)")
            append(srcMd5 == dstMd5 ? "✓✓ 验证通过，导入完成" : "✗ md5 不匹配")
            DispatchQueue.main.async { busy = false }
        }
    }

    func chmod(_ p: String, _ m: mode_t) { p.withCString { chmod($0, m) } }
}
