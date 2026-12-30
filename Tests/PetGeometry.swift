import Foundation

enum PetGeometry {
    static var count = 0
    static func check(_ ok: Bool, _ label: String) {
        guard ok else {
            print("FAIL", label)
            exit(1)
        }
        count += 1
        print("PASS", label)
        fflush(stdout)
    }

    static func run() {
        let screen = CGRect(x: -1440, y: -170, width: 1440, height: 900)
        let primary = CGRect(x: 0, y: 35, width: 1280, height: 630)
        let pos = [-455.0, -170]
        check(PetSize.display(for: pos, screens: [primary, screen], fallback: primary) == screen, "恢复到负坐标副屏")
        check(PetSize.display(for: pos, screens: [primary], fallback: primary) == primary, "副屏断开后选择主屏")
        let standard = PetSize.panel(285, in: screen, focus: false, wide: false, aspect: 0.52)
        let focused = PetSize.panel(285, in: screen, focus: true, wide: false, aspect: 0.52)
        check(abs(focused.height / standard.height - 0.76) < 0.0001, "保留专注模式缩放")
        let wide = PetSize.panel(600, in: primary, focus: false, wide: true, aspect: 2.5)
        check(wide.width <= primary.width * 0.65 && wide.height <= primary.height * 0.95 + 0.1, "横向立绘和矮屏限制")
        for display in [screen, primary] {
            var cases = 0
            for x in [display.minX, display.midX - 100, display.maxX - 200] {
                for y in [display.minY, display.midY - 124, display.maxY - 250] {
                    let start = CGRect(x: x, y: y, width: 200, height: 250)
                    for aspect in [0.42, 1.17, 2.10] {
                        let anchor = PetSize.Anchor(start, screen: display, aspect: aspect)
                        for n in stride(from: 140.0, through: 600.0, by: 5.0) {
                            let size = PetSize.panel(n, in: display, focus: false, wide: aspect > 1, aspect: aspect)
                            let rect = anchor.fit(size)
                            guard display.insetBy(dx: -0.01, dy: -0.01).contains(rect),
                                y != display.minY || rect.minY == y
                            else {
                                check(false, "超出可见屏幕边界")
                                return
                            }
                            cases += 1
                        }
                    }
                }
            }
            check(cases == 2511, "屏边与底边定位 \(cases) 组")
        }
        let original = CGRect(x: 400, y: 70, width: 180, height: 250)
        let moving = PetSize.Anchor(original, screen: primary, aspect: 0.52)
        let peer = CGRect(x: 595, y: 70, width: 220, height: 360)
        let adjusted = moving.fit(CGSize(width: 510, height: 540), avoiding: [peer])
        check(
            !adjusted.insetBy(dx: adjusted.width * 0.19, dy: 8).intersects(peer.insetBy(dx: peer.width * 0.19, dy: 8))
                && adjusted.midX < original.midX, "放大后避开同伴")
        var prefs = RoomSettings()
        prefs.options["测试甲"] = .init(size: 700)
        prefs.options["测试乙"] = .init(size: 50)
        prefs.normalize()
        check(prefs.options["测试甲"]?.size == 600 && prefs.options["测试乙"]?.size == 140, "迁移存档沿用统一上下限")
        print("桌宠缩放通过", count, "项")
    }
}
