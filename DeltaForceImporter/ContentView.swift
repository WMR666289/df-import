//
//  ContentView.swift  (v2)
//  三角洲 iOS 导入器
//
//  改进点：
//    · md5 改流式（原版把整个文件读进内存，大 pak 直接爆）
//    · 复制改分块 + 进度（原版 copyItem 无进度，1.8GB 像卡死）
//    · 加「诊断」按钮，把 entitlements / 符号 / 扩展结果全打出来
//    · 加「回滚」按钮
//    · pak 列表从目录实时读取，不再写死文件名
//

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
    @State private var paksDir = ""
    @State private var pakList: [String] = []
    @State private var selectedTarget = ""
    @State private var srcPak = ""
    @State private var log = ""
    @State private var busy = false
    @State private var progress: Double = 0
    @State private var showPicker = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("状态")) {
                    row("paks 目录", paksDir.isEmpty ? "未检测" : "已找到", paksDir.isEmpty ? .secondary : .green)
                    if !paksDir.isEmpty {
                        Text(paksDir).font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    row("待替换", selectedTarget.isEmpty ? "未选择" : selectedTarget,
                        selectedTarget.isEmpty ? .secondary : .blue)
                    row("源 pak", srcPak.isEmpty ? "未选择" : (srcPak as NSString).lastPathComponent,
                        srcPak.isEmpty ? .secondary : .blue)
                }

                Section {
                    Button("① 诊断（权限 / App Group / 符号）") { diagnose() }
                        .disabled(busy)
                    Button("② 检测游戏目录") { detect() }
                        .disabled(busy)
                    Button("③ 选择要导入的 pak") { showPicker = true }
                        .disabled(busy)
                    Button("④ 一键导入（备份+替换+校验）") { doImport() }
                        .disabled(busy || paksDir.isEmpty || selectedTarget.isEmpty || srcPak.isEmpty)
                    Button("↩︎ 回滚到最近一次备份") { rollback() }
                        .disabled(busy || paksDir.isEmpty || selectedTarget.isEmpty)
                }

                if busy {
                    Section(header: Text("进度")) {
                        ProgressView(value: progress)
                        Text(String(format: "%.1f%%", progress * 100))
                            .font(.system(size: 11, design: .monospaced))
                    }
                }

                if !pakList.isEmpty {
                    Section(header: Text("paks 目录内容（点选要替换的）")) {
                        ForEach(pakList, id: \.self) { p in
                            Button {
                                selectedTarget = p
                                append("已选目标: \(p)")
                            } label: {
                                HStack {
                                    Text(p).font(.system(size: 10, design: .monospaced)).lineLimit(1)
                                    Spacer()
                                    if p == selectedTarget { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }

                Section(header: Text("日志")) {
                    ScrollView {
                        Text(log.isEmpty ? "(就绪)" : log)
                            .font(.system(size: 10, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 320)
                    Button("清空") { log = "" }
                }
            }
            .navigationTitle("三角洲 iOS 导入器")
            .fileImporter(isPresented: $showPicker,
                          allowedContentTypes: [.data],
                          allowsMultipleSelection: false) { r in
                if case .success(let urls) = r, let u = urls.first {
                    _ = u.startAccessingSecurityScopedResource()
                    let dst = NSTemporaryDirectory() + "src_" + u.lastPathComponent
                    try? FileManager.default.removeItem(atPath: dst)
                    do {
                        try FileManager.default.copyItem(atPath: u.path, toPath: dst)
                        srcPak = dst
                        append("✓ 已载入 \(u.lastPathComponent)")
                    } catch { append("✗ 载入失败：\(error.localizedDescription)") }
                    u.stopAccessingSecurityScopedResource()
                }
            }
        }
    }

    // ---------- UI 小工具 ----------
    func row(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack {
            Text(k).font(.system(size: 11))
            Spacer()
            Text(v).font(.system(size: 11, design: .monospaced)).foregroundColor(c).lineLimit(1)
        }
    }
    func append(_ s: String) { DispatchQueue.main.async { log += s + "\n" } }
    func setBusy(_ b: Bool) { DispatchQueue.main.async { busy = b } }
    func setProg(_ p: Double) { DispatchQueue.main.async { progress = p } }

    // ---------- ① 诊断 ----------
    func diagnose() {
        setBusy(true); append("===== 诊断 =====")
        DispatchQueue.global().async {
            append("-- 运行时 entitlements --")
            append(SEDumpEntitlements())

            var e: NSString?
            if SEInit(&e) {
                append("✓ 私有符号加载成功")
            } else {
                append("✗ 符号加载失败：\(e ?? "未知")")
                setBusy(false); return
            }

            append("-- 尝试对 Bundle 根目录申请扩展 --")
            var e2: NSString?
            if SEGrantPath("/private/var/containers/Bundle/Application", &e2) {
                append("✓ Bundle 根目录扩展成功")
            } else {
                append("✗ Bundle 扩展失败：\(e2 ?? "未知")")
            }

            append("-- 列出 Bundle 下的 App --")
            let list = SEListDir("/private/var/containers/Bundle/Application") ?? []
            append("  共 \(list.count) 项")
            for d in list.prefix(20) { append("    \(d)") }

            setBusy(false)
        }
    }

    // ---------- ② 检测目录 ----------
    func detect() {
        setBusy(true); append("===== 检测游戏 =====")
        DispatchQueue.global().async {
            var e: NSString?
            if let d = SEResolvePaksDir(&e) {
                let items = SEListDir(d) ?? []
                DispatchQueue.main.async {
                    paksDir = d
                    pakList = items.filter { $0.hasSuffix(".pak") }.sorted()
                }
                append("✓ paks: \(d)")
                append("✓ 目录内 pak 数量: \(items.filter{ $0.hasSuffix(".pak") }.count)")
                // 默认选中已知的 chunk31
                if let t = items.first(where: { $0.contains("pakchunk31") }) {
                    DispatchQueue.main.async { selectedTarget = t }
                    append("  默认选中: \(t)")
                }
            } else {
                append("✗ 未找到游戏：\(e ?? "未知")")
            }
            setBusy(false)
        }
    }

    func targetFullPath() -> String { paksDir + "/" + selectedTarget }

    // ---------- 流式 md5 ----------
    func md5Stream(_ path: String, cb: ((Double) -> Void)? = nil) -> String? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        var hasher = Insecure.MD5()
        var done: UInt64 = 0
        let chunk: Int = 4 * 1024 * 1024
        while true {
            let d = fh.readData(ofLength: chunk)
            if d.isEmpty { break }
            hasher.update(data: d)
            done += UInt64(d.count)
            if let cb = cb, size > 0 { cb(Double(done) / Double(size)) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // ---------- 分块复制 + 进度 ----------
    func copyStream(_ src: String, _ dst: String) -> Bool {
        let fm = FileManager.default
        try? fm.removeItem(atPath: dst)
        fm.createFile(atPath: dst, contents: nil)
        guard let inH = FileHandle(forReadingAtPath: src),
              let outH = FileHandle(forWritingAtPath: dst) else { return false }
        defer { try? inH.close(); try? outH.close() }
        let sattrs = (try? fm.attributesOfItem(atPath: src)) ?? [:]
        let size = (sattrs[.size] as? NSNumber)?.uint64Value ?? 0
        var done: UInt64 = 0
        let chunk = 4 * 1024 * 1024
        while true {
            let d = inH.readData(ofLength: chunk)
            if d.isEmpty { break }
            outH.write(d)
            done += UInt64(d.count)
            if size > 0 { setProg(Double(done) / Double(size)) }
        }
        return done == size
    }

    // ---------- ④ 导入 ----------
    func doImport() {
        setBusy(true); setProg(0); append("===== 开始导入 =====")
        DispatchQueue.global().async {
            let fm = FileManager.default
            let tgt = targetFullPath()
            append("目标: \(tgt)")

            // 1) 源文件校验
            guard let srcMd5 = md5Stream(srcPak) else {
                append("✗ 读不到源 pak"); setBusy(false); return
            }
            append("源 md5: \(srcMd5)")

            // 2) 对目标目录申请扩展
            var e: NSString?
            if SEGrantPath((tgt as NSString).deletingLastPathComponent, &e) {
                append("✓ 目标目录扩展成功")
            } else {
                append("✗ 目标目录扩展失败：\(e ?? "未知")")
                setBusy(false); return
            }

            // 3) 备份
            let ts = Int(Date().timeIntervalSince1970)
            let bak = "\(tgt).bak_\(ts)"
            var ownerAttrs: [FileAttributeKey: Any] = [:]
            if fm.fileExists(atPath: tgt) {
                ownerAttrs = (try? fm.attributesOfItem(atPath: tgt)) ?? [:]
                try? fm.removeItem(atPath: bak)
                if (try? fm.copyItem(atPath: tgt, toPath: bak)) != nil {
                    append("✓ 已备份: \(bak)")
                } else {
                    append("⚠ 备份失败，中止（不冒险覆盖）"); setBusy(false); return
                }
            }

            // 4) 替换
            append("正在写入…")
            if !self.copyStream(srcPak, tgt) {
                append("✗ 写入失败（可能权限不足或被占用）")
                append("  尝试恢复备份…")
                try? fm.removeItem(atPath: tgt)
                try? fm.copyItem(atPath: bak, toPath: tgt)
                setBusy(false); return
            }
            append("✓ 写入完成")

            // 5) 权限对齐
            if let perm = ownerAttrs[.posixPermissions] as? NSNumber {
                _ = chmod(tgt, mode_t(perm.intValue))
            } else {
                _ = chmod(tgt, 0o644)
            }
            if let owner = ownerAttrs[.ownerAccountName] as? String,
               let grp = ownerAttrs[.groupOwnerAccountName] as? String {
                owner.withCString { op in
                    grp.withCString { gp in
                        _ = chown(tgt, op, gp)
                    }
                }
            }
            append("✓ 权限已对齐")

            // 6) 校验
            append("正在校验…")
            guard let dstMd5 = md5Stream(tgt) else {
                append("✗ 读不回目标文件"); setBusy(false); return
            }
            append("目标 md5: \(dstMd5)")
            if srcMd5 == dstMd5 {
                append("✓✓ 校验通过")
                append("回滚命令: cp -f \"\(bak)\" \"\(tgt)\"")
            } else {
                append("✗ md5 不一致，回滚")
                try? fm.removeItem(atPath: tgt)
                try? fm.copyItem(atPath: bak, toPath: tgt)
            }
            setBusy(false)
        }
    }

    // ---------- 回滚 ----------
    func rollback() {
        setBusy(true); append("===== 回滚 =====")
        DispatchQueue.global().async {
            let fm = FileManager.default
            let tgt = targetFullPath()
            let dir = (tgt as NSString).deletingLastPathComponent
            var e: NSString?
            guard SEGrantPath(dir, &e) else {
                append("✗ 扩展失败：\(e ?? "未知")"); setBusy(false); return
            }
            let items = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
            let baks = items.filter { $0.hasPrefix(selectedTarget + ".bak_") }.sorted()
            guard let last = baks.last else { append("✗ 没有备份"); setBusy(false); return }
            let bak = dir + "/" + last
            append("使用备份: \(last)")
            try? fm.removeItem(atPath: tgt)
            if (try? fm.copyItem(atPath: bak, toPath: tgt)) != nil {
                _ = chmod(tgt, 0o644)
                append("✓ 已回滚")
            } else {
                append("✗ 回滚失败")
            }
            setBusy(false)
        }
    }
}
