#if os(macOS)
import AppKit
import SceneKit
import ImageIO
import UniformTypeIdentifiers
import PrismGlass

@MainActor
final class RecordTable:NSObject,NSTableViewDataSource,NSTableViewDelegate {
    let rows:[(String,String,String)]=[("Sunshine Coast","60 → 80","已核对"),("Twin Waters","60 → 60","一致"),
        ("Maroochydore","80 → 80","一致"),("Mooloolaba","40 → 50","需补充照片")]
    var onSelect:((String)->Void)?
    func numberOfRows(in tableView:NSTableView)->Int{rows.count}
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView?{
        let index=tableView.tableColumns.firstIndex(where:{$0 === tableColumn}) ?? 0
        let values=[rows[row].0,rows[row].1,rows[row].2]
        let label=NSTextField(labelWithString:values[index]);label.font = .systemFont(ofSize:12)
        label.lineBreakMode = .byTruncatingTail;return label
    }
    func tableViewSelectionDidChange(_ notification:Notification){guard let table=notification.object as? NSTableView,rows.indices.contains(table.selectedRow)else{return};onSelect?(rows[table.selectedRow].0)}
}

@MainActor
final class NativeChart:NSView {
    override var isFlipped:Bool{true}
    override func draw(_ dirtyRect:NSRect){
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        for i in 0...3{let p=NSBezierPath();let y=CGFloat(i)*(bounds.height-20)/3+10;p.move(to:NSPoint(x:0,y:y));p.line(to:NSPoint(x:bounds.width,y:y));p.lineWidth=0.5;p.stroke()}
        let values:[CGFloat]=[0.56,0.46,0.61,0.40,0.49,0.33,0.38,0.27,0.35,0.17,0.25,0.20]
        let path=NSBezierPath();for(i,value)in values.enumerated(){let p=NSPoint(x:CGFloat(i)/CGFloat(values.count-1)*bounds.width,y:12+value*(bounds.height-24));if i==0{path.move(to:p)}else{path.line(to:p)}}
        path.lineWidth=2;path.lineCapStyle = .round;path.lineJoinStyle = .round
        NSColor(calibratedRed:0.37,green:0.52,blue:0.52,alpha:1).setStroke();path.stroke()
    }
}

@MainActor
final class DemoDelegate:NSObject,NSApplicationDelegate {
    var window:NSWindow!
    var scene:PrismSceneView!
    private let document=PrismLayoutView()
    private let scroll=NSScrollView()
    private let titleLabel=NSTextField(labelWithString:"PRISM / NATIVE")
    private let subtitle=NSTextField(labelWithString:"一块玻璃，多种原生交互。")
    private let notice=NSTextField(labelWithString:"准备就绪")
    private var panels:[(PrismPanel,CGFloat)]=[]
    private var sceneButtons:[PrismButton]=[]
    private var dialog:PrismDialogController?
    private let records=RecordTable()
    private var clickCount=0
    private var primaryButton:PrismButton!
    private var volume:PrismSlider!
    private var switchControl:PrismSwitch!
    private var spinner:PrismSpinner!

    func applicationDidFinishLaunching(_ notification:Notification){
        do{
            scene=try PrismSceneView(frame:NSRect(x:0,y:0,width:1080,height:820),background:.paper)
            window=NSWindow(contentRect:scene.frame,styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            window.title="Prism — 原生液态玻璃";window.contentView=scene;window.minSize=NSSize(width:620,height:650)
            installMenu();build();window.center();window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
            scene.onRenderError={error in fputs("Prism Metal error: \(error.localizedDescription)\n",stderr)}
            if CommandLine.arguments.contains("--smoke") {
                DispatchQueue.main.asyncAfter(deadline:.now()+2){[weak self] in self?.smoke()}
            }
        }catch{
            fputs("Prism could not start: \(error.localizedDescription)\n",stderr)
            if CommandLine.arguments.contains("--smoke"){exit(1)}
            let alert=NSAlert();alert.messageText="原生玻璃初始化失败";alert.informativeText=error.localizedDescription;alert.runModal();NSApp.terminate(nil)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    private func installMenu(){
        let main=NSMenu(),appMenu=NSMenu(),item=NSMenuItem();item.submenu=appMenu;main.addItem(item)
        appMenu.addItem(withTitle:"退出 Prism",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenu(title:"编辑"),editItem=NSMenuItem();editItem.title="编辑";editItem.submenu=edit;main.addItem(editItem)
        for(title,selector,key)in [("撤销",Selector(("undo:")),"z"),("剪切",#selector(NSText.cut(_:)),"x"),("复制",#selector(NSText.copy(_:)),"c"),("粘贴",#selector(NSText.paste(_:)),"v"),("全选",#selector(NSText.selectAll(_:)),"a")]{edit.addItem(withTitle:title,action:selector,keyEquivalent:key)}
        NSApp.mainMenu=main
    }
    private func label(_ text:String,size:CGFloat=13,weight:NSFont.Weight = .regular)->NSTextField{
        let label=NSTextField(labelWithString:text);label.font = .systemFont(ofSize:size,weight:weight);label.lineBreakMode = .byTruncatingTail;return label
    }
    private func add(_ view:NSView,to parent:NSView,_ frame:NSRect){view.frame=frame;parent.addSubview(view)}
    private func card(_ title:String,_ subtitle:String,height:CGFloat)->PrismPanel{
        let card=PrismPanel(frame:.zero);card.cornerRadius=25;card.isVeil=true;card.isOpticalCarrier=false
        let heading=label(title,size:18,weight:.semibold),copy=label(subtitle,size:11);copy.textColor = .secondaryLabelColor
        add(heading,to:card,CGRect(x:22,y:20,width:400,height:26));add(copy,to:card,CGRect(x:22,y:49,width:400,height:18))
        panels.append((card,height));document.addSubview(card);return card
    }
    private func build(){
        titleLabel.font = .systemFont(ofSize:24,weight:.semibold);subtitle.font = .systemFont(ofSize:13);subtitle.textColor = .secondaryLabelColor
        notice.font = .systemFont(ofSize:11);notice.textColor = .secondaryLabelColor
        [titleLabel,subtitle,notice].forEach{scene.contentView.addSubview($0)}
        for(title,bg)in [("纯白",PrismBackground.paper),("极光",.aurora),("花园",.garden),("网格",.grid),("暮色",.dusk)]{
            let button=PrismButton(title){[weak self] in self?.scene.background=bg;self?.notice.stringValue="已切换至\(title)背景"}
            sceneButtons.append(button);scene.contentView.addSubview(button)
        }
        scroll.drawsBackground=false;scroll.borderType = .noBorder;scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true
        scroll.contentView.postsBoundsChangedNotifications=true;scroll.documentView=document;scene.contentView.addSubview(scroll)
        buildSelection();buildFields();buildAdjustment();buildWindows();buildData();buildFiles();buildAccount();buildSpatial()
        scene.contentView.onLayout={ [weak self] root in self?.layout(root.bounds.size) }
        layout(scene.bounds.size)
    }
    private func layout(_ size:CGSize){
        titleLabel.frame=CGRect(x:28,y:25,width:400,height:33);subtitle.frame=CGRect(x:29,y:65,width:400,height:22)
        for(i,button)in sceneButtons.enumerated(){button.frame=CGRect(x:28+CGFloat(i)*80,y:101,width:72,height:36)}
        notice.frame=CGRect(x:28,y:size.height-24,width:max(0,size.width-56),height:18)
        scroll.frame=CGRect(x:10,y:154,width:size.width-20,height:max(0,size.height-188))
        let available=scroll.contentSize.width,columns=available>=850 ? 2 : 1
        let gap:CGFloat=20,width=(available-36-CGFloat(columns-1)*gap)/CGFloat(columns)
        var offsets=Array(repeating:CGFloat(8),count:columns)
        for(i,entry)in panels.enumerated(){let column=i%columns
            entry.0.frame=CGRect(x:18+CGFloat(column)*(width+gap),y:offsets[column],width:width,height:entry.1)
            offsets[column]+=entry.1+gap
        }
        document.frame=CGRect(x:0,y:0,width:available,height:(offsets.max() ?? 0)+16)
        scene.invalidate()
    }
    private func buildSelection(){
        let card=card("选择与操作","按下、切换、松手，光线随形变移动。",height:330)
        primaryButton=PrismButton("保存设置"){[weak self]in guard let self else{return};self.clickCount+=1;self.notice.stringValue="已保存设置 · \(self.clickCount) 次"}
        add(primaryButton,to:card,CGRect(x:22,y:84,width:112,height:40))
        let favorite=PrismButton("☆");favorite.onPress={ [weak favorite] in favorite?.title=favorite?.title=="☆" ? "★" : "☆" }
        add(favorite,to:card,CGRect(x:146,y:84,width:48,height:40))
        let disabled=PrismButton("不可用");disabled.isEnabled=false;add(disabled,to:card,CGRect(x:206,y:84,width:92,height:40))
        let tabs=PrismSegmentedControl(["日","周","月"]);tabs.onChange={ [weak self] index in self?.notice.stringValue="已选择\(["日","周","月"][index])视图" }
        add(tabs,to:card,CGRect(x:22,y:143,width:276,height:40))
        switchControl=PrismSwitch(on:true,label:"即时同步");switchControl.onChange={ [weak self] value in self?.notice.stringValue=value ? "同步已启用" : "同步已暂停" }
        add(label("即时同步"),to:card,CGRect(x:22,y:207,width:140,height:22));add(switchControl,to:card,CGRect(x:240,y:199,width:56,height:32))
        let check=PrismCheckBox("保留本地副本",checked:true);add(check,to:card,CGRect(x:22,y:245,width:180,height:32))
        let mixed=PrismCheckBox("部分选中");mixed.allowsMixedState=true;mixed.state = .mixed;add(mixed,to:card,CGRect(x:212,y:245,width:160,height:32))
        add(PrismRadioButton("标准",group:"quality",selected:true),to:card,CGRect(x:22,y:284,width:120,height:30))
        add(PrismRadioButton("精细",group:"quality"),to:card,CGRect(x:165,y:284,width:120,height:30))
    }
    private func buildFields(){
        let card=card("输入与编辑","系统输入法、选区、撤销与键盘导航。",height:330)
        let search=PrismTextField(placeholder:"搜索记录…");search.onChange={ [weak self] value in self?.notice.stringValue=value.isEmpty ? "搜索已清空" : "查询：\(value)" }
        add(search,to:card,CGRect(x:22,y:84,width:330,height:40))
        let select=PrismComboBox(["Sunshine Coast","Brisbane","Gold Coast"]);add(select,to:card,CGRect(x:22,y:140,width:330,height:40))
        let note=PrismTextArea(text:"点击这里输入备注。\n支持原生文本编辑与中文输入法。");add(note,to:card,CGRect(x:22,y:197,width:330,height:105))
    }
    private func buildAdjustment(){
        let card=card("调整与反馈","滑块和进度条共享折射材质。",height:330)
        let amount=label("音量 · 64",size:12);add(amount,to:card,CGRect(x:22,y:83,width:200,height:22))
        volume=PrismSlider(value:64,label:"音量");add(volume,to:card,CGRect(x:22,y:113,width:330,height:36))
        let progress=PrismProgress(value:64);add(progress,to:card,CGRect(x:22,y:173,width:330,height:14))
        volume.onChange={value in amount.stringValue="音量 · \(Int(value))";progress.setValue(value)}
        let stepper=PrismStepper(value:3);add(stepper,to:card,CGRect(x:22,y:208,width:150,height:40))
        stepper.onChange={ [weak self] value in self?.notice.stringValue="数量：\(value)" }
        spinner=PrismSpinner(running:false);add(spinner,to:card,CGRect(x:207,y:208,width:40,height:40))
        let animate=PrismButton("开始加载");animate.onPress={ [weak self,weak animate] in guard let self else{return};if self.spinner.isRunning{self.spinner.stopAnimation(nil);animate?.title="开始加载"}else{self.spinner.startAnimation(nil);animate?.title="停止加载"}}
        add(animate,to:card,CGRect(x:259,y:208,width:93,height:40))
        let reduced=PrismCheckBox("减少动态");reduced.onChange={ [weak self] state in self?.scene.reducedMotion=state == .on }
        add(reduced,to:card,CGRect(x:22,y:270,width:200,height:32))
    }
    private func buildWindows(){
        let card=card("窗口与材质","原生窗口、确认框和实时材质参数。",height:330)
        let open=PrismButton("打开确认窗口"){ [weak self] in self?.showDialog() }
        add(open,to:card,CGRect(x:22,y:84,width:180,height:40))
        let reset=PrismButton("恢复材质")
        add(reset,to:card,CGRect(x:217,y:84,width:135,height:40))
        let rough=label("雾感 / Roughness · 0.09",size:12);add(rough,to:card,CGRect(x:22,y:149,width:320,height:20))
        let slider=PrismSlider(value:9,min:0,max:65,label:"粗糙度");add(slider,to:card,CGRect(x:22,y:178,width:330,height:36))
        slider.onChange={ [weak self] value in guard let self else{return};var m=self.scene.material;m.roughness=Float(value/100);self.scene.material=m;rough.stringValue=String(format:"雾感 / Roughness · %.2f",value/100) }
        let dispersion=label("色散 / Dispersion · 0.82",size:12);add(dispersion,to:card,CGRect(x:22,y:235,width:320,height:20))
        let color=PrismSlider(value:82,min:0,max:100,label:"色散");add(color,to:card,CGRect(x:22,y:263,width:330,height:36))
        color.onChange={ [weak self] value in guard let self else{return};var m=self.scene.material;m.dispersion=Float(value/100);self.scene.material=m;dispersion.stringValue=String(format:"色散 / Dispersion · %.2f",value/100) }
        reset.onPress={ [weak self] in
            self?.scene.material=PrismMaterial();slider.setValue(9);color.setValue(82)
            rough.stringValue="雾感 / Roughness · 0.09";dispersion.stringValue="色散 / Dispersion · 0.82"
            self?.notice.stringValue="已恢复 HTML 原版材质"
        }
    }
    private func showDialog(){
        do{dialog=try PrismDialogController(title:"保存本次设置？",message:"这是一张原生 AppKit Sheet。回车确认，Esc 取消；点击关闭按钮也会正确结束当前操作。")
            dialog?.present(on:window){ [weak self] accepted in self?.notice.stringValue=accepted ? "已确认保存" : "已取消";self?.dialog=nil }
        }catch{notice.stringValue=error.localizedDescription}
    }
    private func buildData(){
        let card=card("记录与数据","原生表格虚拟化与原生曲线绘制。",height:380)
        let table=NSTableView();table.backgroundColor = .clear;table.rowHeight=29;table.intercellSpacing=NSSize(width:8,height:4)
        for(id,title,width)in [("place","地点",156.0),("limit","限速",84.0),("status","状态",100.0)]{
            let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier(id));column.title=title;column.width=width;table.addTableColumn(column)
        }
        table.delegate=records;table.dataSource=records;table.style = .plain
        records.onSelect={ [weak self] place in self?.notice.stringValue="已选择 \(place)" }
        let container=NSScrollView();container.drawsBackground=false;container.hasVerticalScroller=true;container.documentView=table
        add(container,to:card,CGRect(x:22,y:84,width:330,height:161))
        add(NativeChart(),to:card,CGRect(x:22,y:267,width:330,height:85))
    }
    private func buildFiles(){
        let card=card("文件与日期","直接读取本地文件，保留系统文件选择器。",height:380)
        let open=PrismButton("选择背景图片"){ [weak self] in self?.chooseImage() }
        add(open,to:card,CGRect(x:22,y:84,width:180,height:40))
        let date=NSDatePicker();date.datePickerStyle = .clockAndCalendar;date.datePickerElements = .yearMonthDay;date.dateValue=Date()
        date.drawsBackground=false;add(date,to:card,CGRect(x:22,y:145,width:330,height:208))
    }
    private func chooseImage(){
        let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.allowsMultipleSelection=false;panel.canChooseDirectories=false
        panel.beginSheetModal(for:window){[weak self]response in
            guard response == .OK,let url=panel.url,let source=CGImageSourceCreateWithURL(url as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil)else{return}
            self?.scene.setBackdrop(image);self?.notice.stringValue="已加载 \(url.lastPathComponent)"
        }
    }
    private func buildAccount(){
        let card=card("账户与状态","原生表单演示，不会发送任何登录信息。",height:320)
        let email=PrismTextField(placeholder:"邮箱");add(email,to:card,CGRect(x:22,y:84,width:330,height:40))
        let password=PrismSecureField(placeholder:"密码");add(password,to:card,CGRect(x:22,y:141,width:330,height:40))
        let status=label("输入内容后可验证本地表单。",size:12);status.textColor = .secondaryLabelColor
        let login=PrismButton("验证表单"){
            let valid=email.stringValue.contains("@") && password.stringValue.count>=6
            status.stringValue=valid ? "表单有效，可连接你的业务逻辑。" : "请填写邮箱与至少 6 位密码。"
            status.textColor=valid ? .systemGreen : .systemRed
        }
        add(login,to:card,CGRect(x:22,y:202,width:140,height:40));add(status,to:card,CGRect(x:22,y:266,width:330,height:25))
    }
    private func buildSpatial(){
        let card=card("原生 3D 空间","SceneKit 场景，可拖动旋转。",height:320)
        let view=SCNView(frame:CGRect(x:22,y:82,width:330,height:210));view.backgroundColor = .clear
        view.allowsCameraControl=true;view.autoenablesDefaultLighting=true;view.rendersContinuously=false;view.isPlaying=false
        let world=SCNScene();let camera=SCNNode();camera.camera=SCNCamera();camera.position=SCNVector3(0,0,5);world.rootNode.addChildNode(camera)
        let pane=SCNBox(width:2.8,height:1.65,length:0.16,chamferRadius:0.18)
        let glass=SCNMaterial();glass.lightingModel = .physicallyBased;glass.diffuse.contents=NSColor(calibratedRed:0.8,green:0.87,blue:0.9,alpha:1)
        glass.roughness.contents=0.23;glass.metalness.contents=0.0;glass.transparency=0.65;glass.fresnelExponent=1.8;pane.materials=[glass]
        let node=SCNNode(geometry:pane);node.eulerAngles=SCNVector3(0.15,-0.32,-0.06);world.rootNode.addChildNode(node)
        let sphere=SCNSphere(radius:0.55);sphere.firstMaterial?.diffuse.contents=NSColor(calibratedRed:0.48,green:0.63,blue:0.59,alpha:1)
        let object=SCNNode(geometry:sphere);object.position=SCNVector3(-0.5,0.2,-0.9);world.rootNode.addChildNode(object)
        view.scene=world;card.addSubview(view)
    }
    private func smoke(){
        guard scene.renderError == nil,(scene.renderingStats["frames"] as? Int ?? 0)>0 else{fputs("FAIL: no successful Metal frame. \(scene.renderError?.localizedDescription ?? "No drawable")\n",stderr);exit(1)}
        primaryButton.performClick(nil)
        guard clickCount==1 else{fputs("FAIL: native button target/action\n",stderr);exit(1)}
        switchControl.performClick(nil)
        guard !switchControl.isOn else{fputs("FAIL: native switch state\n",stderr);exit(1)}
        volume.setValue(73)
        guard volume.doubleValue==73 else{fputs("FAIL: native slider value\n",stderr);exit(1)}
        if let index=CommandLine.arguments.firstIndex(of:"--snapshot-dir"),CommandLine.arguments.indices.contains(index+1){
            do{let directory=URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true);try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                let image=try scene.opticalSnapshot();let url=directory.appendingPathComponent("swift-native-optics.png")
                guard let destination=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)else{throw PrismGlassError.unsupported("PNG writer")}
                CGImageDestinationAddImage(destination,image,nil);guard CGImageDestinationFinalize(destination)else{throw PrismGlassError.unsupported("PNG write")}
                let report:[String:Any]=["status":"passed","scope":"macOS native Metal frame and AppKit semantic smoke","stats":scene.renderingStats]
                let data=try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]);try data.write(to:directory.appendingPathComponent("swift-native-smoke.json"))
            }catch{fputs("FAIL: \(error.localizedDescription)\n",stderr);exit(1)}
        }
        print("PASS: Metal frame; NSButton target/action; native switch; native slider. These checks do not establish cross-platform pixel equality.")
        NSApp.terminate(nil)
    }
}

@main
struct PrismDemo {
    @MainActor static func main(){let application=NSApplication.shared;let delegate=DemoDelegate();application.delegate=delegate;application.setActivationPolicy(.regular);application.run();withExtendedLifetime(delegate){}}
}
#else
import Foundation
@main
struct PrismDemo {
    static func main(){print("The executable demo is for macOS. Embed the PrismGlass library in an iOS app with PrismNativeView.")}
}
#endif
