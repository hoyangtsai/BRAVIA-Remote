import SwiftUI
import WebKit
import AppKit
import ServiceManagement

enum Mode: Int, CaseIterable {
    case desktop, normal, pinned
    var label: String { ["桌面小工具", "一般視窗", "置頂視窗"][rawValue] }
    var level: NSWindow.Level {
        switch self {
        case .desktop: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        case .normal: return .normal
        case .pinned: return .floating
        }
    }
}

final class RemoteWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class Panel: NSWindow {
    var desktopWidget = false
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    func startWidgetDrag(_ event: NSEvent) {
        guard desktopWidget, isMovable else { return }
        dragStart = (convertPoint(toScreen: event.locationInWindow), frame.origin)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            dragStart = nil
            // Intercept before WebKit can dispatch a TV command.
            if desktopWidget && event.modifierFlags.contains(.option) {
                startWidgetDrag(event)
                return
            }
        }
        if let start = dragStart {
            switch event.type {
            case .leftMouseDragged:
                guard desktopWidget, isMovable else { return }
                let point = convertPoint(toScreen: event.locationInWindow)
                setFrameOrigin(NSPoint(x: start.origin.x + point.x - start.mouse.x,
                                       y: start.origin.y + point.y - start.mouse.y))
                return
            case .leftMouseUp:
                dragStart = nil
                return
            default: break
            }
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
final class Handle: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard window?.isMovable == true else { return }
        if let panel = window as? Panel, panel.desktopWidget {
            panel.startWidgetDrag(event)
        } else {
            window?.performDrag(with:event)
        }
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if window?.isMovable == true { addCursorRect(bounds, cursor: .openHand) }
    }
}
struct Grip: NSViewRepresentable {
    func makeNSView(context:Context) -> Handle { Handle() }
    func updateNSView(_ view:Handle, context:Context) {}
}
struct Page: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context:Context) -> WKWebView { web }
    func updateNSView(_ view:WKWebView, context:Context) {}
}
final class Status: ObservableObject {
    @Published var mode: Mode = .desktop
    @Published var locked = false
    @Published var failed = false
    @Published var message="正在連線…"
}
final class ToolbarButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

struct SettingsButton: NSViewRepresentable {
    let host: Controller

    func makeNSView(context: Context) -> NSButton {
        let button = ToolbarButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "App 設定")!,
                              target: host, action: #selector(Controller.showSettings(_:)))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = "App 設定"
        button.setAccessibilityLabel("App 設定")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {}
}
struct CollapseButton: NSViewRepresentable {
    let host: Controller
    func makeNSView(context: Context) -> NSButton {
        let button = ToolbarButton(image: NSImage(systemSymbolName:"minus", accessibilityDescription:"收起到選單列")!,
                                   target:host, action:#selector(Controller.hide))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = "收起到選單列"
        button.setAccessibilityLabel("收起到選單列")
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {}
}

struct Remote:View {
    let host:Controller
    @ObservedObject var state:Status
    var body:some View {
        VStack(spacing:0){
            if state.mode != .desktop {
            HStack(spacing:0){
                CollapseButton(host:host).frame(width:34,height:28)
                if state.locked || state.mode == .pinned {
                    Spacer(minLength:0)
                } else {
                    Grip().frame(maxWidth:.infinity).frame(height:28).help("拖曳移動視窗")
                }
                SettingsButton(host:host).frame(width:30,height:28)
                Button(action:host.home){Image(systemName:"arrow.clockwise").frame(width:30,height:28)}.help("回到遙控器")
                Button(action:host.togglePin){Image(systemName:state.mode == .pinned ? "pin.fill":"pin").frame(width:30,height:28).contentShape(Rectangle())}.help(state.mode == .pinned ? "取消釘選" : "置頂並固定位置")
            }.buttonStyle(.plain).foregroundStyle(.secondary).frame(height:28)
            }
            if !state.message.isEmpty {
                VStack(spacing:6) {
                    Text(state.message).font(.caption).multilineTextAlignment(.center)
                    if state.failed {
                        HStack {
                            Button("重試", action:host.home)
                            Button("修改網址", action:host.editAddress)
                        }.controlSize(.small)
                    }
                }.padding(6)
            }
            Page(web:host.web).frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay(alignment:.topLeading) {
                    if state.mode == .desktop && !state.locked && state.message.isEmpty {
                        GeometryReader { area in
                            // Reserve the power button and the first row of shortcuts.
                            Grip().frame(width: area.size.width * 0.74, height: area.size.height * 0.16)
                                .help("拖曳移動，或按住 ⌥ 從任意位置拖曳")
                        }
                    }
                }
        }.background(Color(red:0.04,green:0.04,blue:0.05)).clipShape(RoundedRectangle(cornerRadius:14)).preferredColorScheme(.dark)
    }
}
final class Controller:NSObject,NSApplicationDelegate,WKNavigationDelegate,NSWindowDelegate,NSMenuDelegate {
    let state=Status()
    let panel=Panel(contentRect:NSMakeRect(0,0,300,742),styleMask:[.borderless],backing:.buffered,defer:false)
    let web=RemoteWebView()
    private var address = Address.load()
    private func configureRemote() {
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        guard let file = Bundle.main.url(forResource:"Remote", withExtension:"js"),
              let code = try? String(contentsOf:file, encoding:.utf8),
              let encoded = try? JSONEncoder().encode(address.absoluteString),
              let literal = String(data:encoded, encoding:.utf8) else { return }
        let script = """
        (() => {
          const dashboard = new URL(\(literal));
          if (location.origin !== dashboard.origin) return;
          const onDashboard = () => location.pathname.replace(/\\/+$/, '') === dashboard.pathname.replace(/\\/+$/, '');
          \(code)
        })();
        """
        scripts.addUserScript(WKUserScript(source:script, injectionTime:.atDocumentEnd,
                                            forMainFrameOnly:true, in:.defaultClient))
    }
    @objc func editAddress() {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = "Home Assistant 網址"
        alert.informativeText = "請輸入伺服器或完整的遙控器網址。只填主機時會自動加上 /living-room/0。更換主機後可能需要重新登入。"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:408,height:26))
        field.stringValue = address.absoluteString
        field.placeholderString = "http://casaos.local:8123"
        field.setAccessibilityLabel("Home Assistant 網址")
        field.lineBreakMode = .byClipping
        (field.cell as? NSTextFieldCell)?.isScrollable = true
        alert.accessoryView = field
        alert.addButton(withTitle:"儲存並連線")
        alert.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle:"還原預設值")
        alert.window.initialFirstResponder = field
        alert.window.level = .floating
        while true {
            let result = alert.runModal()
            if result == .alertThirdButtonReturn {
                field.stringValue = Address.fallback.absoluteString
                continue
            }
            guard result == .alertFirstButtonReturn else { return }
            guard let url = Address.parse(field.stringValue) else {
                alert.informativeText = "請輸入有效的 http:// 或 https:// 網址，不含帳密、查詢參數或 #。例如 http://casaos.local:8123"
                continue
            }
            web.stopLoading()
            reloadedForDisconnect = false
            address = url
            UserDefaults.standard.set(url.absoluteString, forKey:Address.key)
            configureRemote()
            show()
            home()
            return
        }
    }
    var item:NSStatusItem!
    func applicationDidFinishLaunching(_ notification:Notification){
        configureRemote()
        web.navigationDelegate=self
        web.underPageBackgroundColor = .black
        panel.title="BRAVIA Remote"
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.hasShadow=true
        panel.isReleasedWhenClosed=false
        let defaults = UserDefaults.standard
        state.locked = defaults.bool(forKey:"locked")
        state.mode = Mode(rawValue: defaults.integer(forKey:"mode")) ?? .desktop
        updateMovement()
        panel.contentView=NSHostingView(rootView:Remote(host:self,state:state))
        panel.delegate = self
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"tv",accessibilityDescription:"BRAVIA Remote")
        item.button?.toolTip="BRAVIA Remote"
        item.menu=makeMenu()
        let bar=NSMenu()
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=makeMenu()
        let edit=NSMenu(title:"Edit")
        for (name,key,action) in [("Copy","c","copy:"),("Paste","v","paste:"),("Select All","a","selectAll:"),("Cut","x","cut:")] {
            edit.addItem(withTitle:name,action:Selector(action),keyEquivalent:key)
        }
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=edit
        NSApp.mainMenu=bar
        applyMode(state.mode)
        home()
    }
    @objc func showSettings(_ sender: NSButton) {
        let menu = makeMenu()
        let y = sender.isFlipped ? sender.bounds.maxY + 2 : sender.bounds.minY - 2
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.minX, y: y), in: sender)
    }

    func makeMenu() -> NSMenu {
        let menu=NSMenu()
        menu.delegate=self
        menu.autoenablesItems=false
        func add(_ label:String,_ action:Selector,_ key:String="",_ tag:Int = -1) {
            let mi=menu.addItem(withTitle:label,action:action,keyEquivalent:key)
            mi.target=self
            mi.tag=tag
        }
        add("顯示遙控器",#selector(show))
        add("收起",#selector(hide),"w")
        menu.addItem(.separator())
        for m in Mode.allCases {add(m.label,#selector(selectMode(_:)),"",100+m.rawValue)}
        add("鎖定位置與大小",#selector(lock),"",10)
        add("放大",#selector(zoom(_:)),"+",11)
        add("縮小",#selector(zoom(_:)),"-",12)
        add("重設大小與位置",#selector(fit),"",13)
        menu.addItem(.separator())
        add("回到遙控器",#selector(home),"r")
        add("Home Assistant 網址…",#selector(editAddress),",")
        add("登入時開啟",#selector(login),"",14)
        add("結束 BRAVIA Remote",#selector(quit),"q")
        return menu
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        for m in Mode.allCases {
            menu.item(withTag:100+m.rawValue)?.state = m == state.mode ? .on : .off
        }
        menu.item(withTag:10)?.state = state.locked ? .on : .off
        for tag in 11...13 {menu.item(withTag:tag)?.isEnabled = !state.locked}
        let status=SMAppService.mainApp.status
        menu.item(withTag:14)?.state = status == .enabled ? .on : (status == .requiresApproval ? .mixed : .off)
    }
    @objc func login(){
        let service=SMAppService.mainApp
        do {
            if service.status == .enabled {try service.unregister();return}
            if service.status != .requiresApproval {try service.register()}
            if service.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
        } catch {
            let alert=NSAlert(error:error)
            alert.informativeText += " 可從系統設定 → 一般 → 登入項目，手動加入 BRAVIA Remote。"
            alert.runModal()
        }
    }
    @objc func lock(){
        state.locked.toggle()
        updateMovement()
        UserDefaults.standard.set(state.locked,forKey:"locked")
    }
    private func updateMovement() {
        panel.desktopWidget = state.mode == .desktop
        panel.isMovableByWindowBackground = false
        panel.isMovable = !state.locked && state.mode != .pinned
    }
    var frameKey:String { "frame-" + String(state.mode.rawValue) }
    var chrome:CGFloat { state.mode == .desktop ? 0 : 28 }
    var changing=false
    func remember(){
        if !changing {UserDefaults.standard.set(NSStringFromRect(panel.frame),forKey:frameKey)}
    }
    func windowDidMove(_ notification: Notification){remember()}
    private func reachable(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            if state.mode != .desktop { return screen.visibleFrame.contains(frame) }
            // Allow a widget across displays or partly behind the Dock.
            let grip = NSRect(x:frame.minX, y:frame.maxY-frame.height*0.16,
                              width:frame.width*0.74, height:frame.height*0.16)
            let visible = screen.visibleFrame.intersection(grip)
            return visible.width >= 44 && visible.height >= 24
        }
    }
    func applicationDidChangeScreenParameters(_ notification:Notification){
        if !reachable(panel.frame) {fit()}
    }
    func place(_ width:CGFloat, in f:NSRect, around center:NSPoint){
        let w=min(max(200,width),min(f.width-20,floor((f.height-20-chrome)*813/1933)))
        let h=ceil(w*1933/813)+chrome
        let x=min(max(f.minX,center.x-w/2),f.maxX-w)
        let y=min(max(f.minY,center.y-h/2),f.maxY-h)
        panel.setFrame(NSMakeRect(round(x),round(y),w,h),display:true)
        remember()
    }
    @objc func fit(){
        guard let f=(panel.screen ?? NSScreen.main)?.visibleFrame else{return}
        let w=min(320,floor((f.height-52)*813/1933))
        place(w,in:f,around:NSPoint(x:f.maxX-w/2-16,y:f.midY))
    }
    @objc func zoom(_ sender:NSMenuItem){
        guard !state.locked,let f=panel.screen?.visibleFrame else{return}
        let a=panel.frame
        place(a.width+(sender.tag==11 ? 20 : -20),in:f,around:NSPoint(x:a.midX,y:a.midY))
    }
    @objc func selectMode(_ sender:NSMenuItem){
        if let mode=Mode(rawValue:sender.tag-100){applyMode(mode)}
    }
    func applyMode(_ mode:Mode){
        let preserveFrame = state.mode != mode && mode != .desktop && state.mode != .desktop
        changing=true
        if !preserveFrame { panel.orderOut(nil) }
        state.mode=mode
        UserDefaults.standard.set(mode.rawValue,forKey:"mode")
        let desktop=mode == .desktop
        updateMovement()
        panel.collectionBehavior = desktop ? [.canJoinAllSpaces,.stationary,.ignoresCycle] : [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.level=mode.level
        panel.hasShadow = !desktop
        if !preserveFrame {
            if let saved=UserDefaults.standard.string(forKey:frameKey),
               reachable(NSRectFromString(saved)){
                panel.setFrame(NSRectFromString(saved),display:true)
            }else{fit()}
        }
        changing=false
        remember()
        show()
    }
    @objc func show(){
        let policy: NSApplication.ActivationPolicy = state.mode == .desktop ? .accessory : .regular
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        if state.mode == .desktop {panel.orderFrontRegardless();return}
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(web)
    }
    @objc func hide(){
        panel.orderOut(nil)
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
    }
    private var timeout: Timer?
    private var monitor: Timer?
    private var offlineSamples = 0
    private var current: WKNavigation?
    private var checking = false
    private var epoch = 0
    private func fail(_ message:String) {
        timeout?.invalidate()
        monitor?.invalidate()
        resetProbe()
        panel.makeFirstResponder(nil)
        web.isHidden = true
        state.failed = true
        state.message = message
    }
    @objc func home(){
        epoch += 1
        checking = false
        monitor?.invalidate()
        timeout?.invalidate()
        offlineSamples = 0
        state.failed = false
        state.message = "正在連線…"
        panel.makeFirstResponder(nil)
        web.isHidden = true
        current = web.load(URLRequest(url:address,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15))
        startTimeout()
    }
    private func startTimeout(){
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval:20,repeats:false) { [weak self] _ in
            guard let self else {return}
            self.web.stopLoading()
            self.fail("連線逾時，請確認網路及伺服器網址。")
        }
    }
    private var sampleID = 0
    private var reloadedForDisconnect = false
    private var visibleAfter = Date.distantPast
    private var canProbe: Bool {
        guard panel.isVisible, panel.occlusionState.contains(.visible),
              !panel.isMiniaturized, !web.isHidden, !web.isLoading,
              let url = web.url else { return false }
        return url.host == address.host && url.scheme == address.scheme &&
            url.port == address.port && url.path == address.path
    }

    // WebKit can suspend the page when another window covers it. Discard
    // outstanding probes and allow HA to resume its socket before sampling.
    private func resetProbe() {
        sampleID += 1
        checking = false
        offlineSamples = 0
        visibleAfter = Date().addingTimeInterval(5)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { resetProbe() }
    func applicationDidBecomeActive(_ notification: Notification) { resetProbe() }
    func applicationDidResignActive(_ notification: Notification) { resetProbe() }

    private func checkConnection() {
        guard canProbe else { resetProbe(); return }
        guard !checking, Date() >= visibleAfter else { return }
        checking = true
        sampleID += 1
        let id = sampleID
        let token = epoch
        let probe = """
        (() => {
          if (document.hidden) return null;
          const hass = document.querySelector('home-assistant')?.hass;
          const connected = hass?.connection?.connected ?? hass?.connected;
          return typeof connected === 'boolean' ? connected : null;
        })()
        """
        web.evaluateJavaScript(probe) { [weak self] result, error in
            guard let self, token == self.epoch, id == self.sampleID else { return }
            self.checking = false
            guard self.canProbe, error == nil, let connected = result as? Bool else {
                self.offlineSamples = 0
                return
            }
            if connected {
                self.offlineSamples = 0
                self.reloadedForDisconnect = false
                if self.state.failed {
                    self.state.failed = false
                    self.state.message = ""
                }
                return
            }

            // Keep the document visible so HA can reconnect. Only a failed
            // navigation should hide the page, never a temporary socket loss.
            self.offlineSamples += 1
            if self.offlineSamples >= 5 && !self.reloadedForDisconnect {
                self.reloadedForDisconnect = true
                self.home()
            } else if self.offlineSamples >= 3 && !self.state.failed {
                self.state.failed = true
                self.state.message = "Home Assistant 連線中斷，正在重新連線…"
            }
        }
    }
    @objc func togglePin(){applyMode(state.mode == .pinned ? .normal : .pinned)}
    @objc func quit(){NSApp.terminate(nil)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        show()
        return true
    }
    func webView(_ webView:WKWebView,didStartProvisionalNavigation navigation:WKNavigation!){
        current=navigation
        epoch += 1
        checking=false
        monitor?.invalidate()
        offlineSamples=0
        state.failed=false
        state.message="正在連線…"
        startTimeout()
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
        guard current === navigation else {return}
        timeout?.invalidate()
        web.isHidden=false
        resetProbe()
        if panel.isKeyWindow { panel.makeFirstResponder(web) }
        state.failed=false
        state.message=""
        monitor?.invalidate()
        monitor=Timer.scheduledTimer(withTimeInterval:4,repeats:true){[weak self] _ in self?.checkConnection()}
    }
    func webView(_ webView:WKWebView, decidePolicyFor response:WKNavigationResponse, decisionHandler:@escaping (WKNavigationResponsePolicy)->Void){
        if response.isForMainFrame, let http=response.response as? HTTPURLResponse,
           http.statusCode >= 400, http.url?.host == address.host, http.url?.path == address.path {
            decisionHandler(.cancel)
            fail("伺服器回應 HTTP \(http.statusCode)，請確認網址及存取權限。")
            return
        }
        decisionHandler(.allow)
    }
    private func navigationFailed(_ navigation:WKNavigation?,_ error:Error){
        guard current === navigation, (error as NSError).code != NSURLErrorCancelled else {return}
        fail(error.localizedDescription)
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        navigationFailed(navigation,error)
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        navigationFailed(navigation,error)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){home()}
}
let app=NSApplication.shared
let controller=Controller()
app.delegate=controller
app.setActivationPolicy(.accessory)
app.run()
