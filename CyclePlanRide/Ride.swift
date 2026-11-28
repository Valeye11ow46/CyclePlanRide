import SwiftUI
import CoreBluetooth
import Charts
import UniformTypeIdentifiers
import UIKit

struct Interval: Identifiable { let id = UUID(); let seconds: Int; let low: Double; let high: Double }
final class WorkoutParser: NSObject, XMLParserDelegate {
 var steps: [Interval] = []; var invalid = false; var inside = false
 func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) { if elementName == "workout" { inside = false } }
 func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String:String]) {
  if e == "workout" { inside = true; return }; guard inside else { return }
  func num(_ k: String) -> Double { Double(a[k] ?? "") ?? -1 }
  func add(_ d: Double,_ l: Double,_ h: Double) { guard d >= 1,d <= 43200,l >= 0,h >= 0,l <= 3,h <= 3, steps.count < 1000 else { invalid = true; return }; steps.append(Interval(seconds:Int(d),low:l,high:h)) }
  switch e { case "SteadyState": add(num("Duration"),num("Power"),num("Power")); case "Warmup","Cooldown","Ramp": add(num("Duration"),num("PowerLow"),num("PowerHigh")); case "IntervalsT": let r = num("Repeat"); guard r >= 1,r <= 100 else { invalid = true; return }; for _ in 0..<Int(r) { add(num("OnDuration"),num("OnPower"),num("OnPower")); add(num("OffDuration"),num("OffPower"),num("OffPower")) }; case "textevent": break; default: invalid = true }
 }
}
final class Trainer: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
 @Published var devices:[CBPeripheral] = []; @Published var status="Bluetooth starting"; @Published var log:[String]=[]; @Published var power:Int?; @Published var cadence:Double?; @Published var hr:Int?; @Published var ready=false; @Published var fault=false; @Published var connected=false
 var central:CBCentralManager!; var trainer:CBPeripheral?; var heart:CBPeripheral?; var cp:CBCharacteristic?; var pending:UInt8?; var sent=Date.distantPast; var lastPower=Date.distantPast; var lastHR=Date.distantPast; var started=false; var minPower=0; var maxPower=500; var increment=1; var rangeKnown=false
 override init(){super.init(); central=CBCentralManager(delegate:self,queue:nil)}
 func centralManagerDidUpdateState(_ central:CBCentralManager){status=central.state == .poweredOn ? "Bluetooth ready" : "Bluetooth unavailable"; if central.state != .poweredOn {ready=false;fault=true;connected=false}}
 func scan(){guard central.state == .poweredOn else{return};devices=[];central.scanForPeripherals(withServices:nil);status="Scanning — pedal to wake trainer"}
 func centralManager(_ central:CBCentralManager,didDiscover p:CBPeripheral,advertisementData:[String:Any],rssi:NSNumber){if !devices.contains(where:{$0.identifier == p.identifier}){devices.append(p)}}
 func connect(_ p:CBPeripheral,heartRate:Bool=false){guard p != trainer,p != heart else{return};central.stopScan(); if heartRate {if let old=heart {central.cancelPeripheralConnection(old)};heart=p} else {guard trainer == nil else {status="Disconnect trainer first";return};trainer=p;fault=false;ready=false;rangeKnown=false;started=false;cp=nil;pending=nil;power=nil;cadence=nil;log=[]};central.connect(p)}
 func centralManager(_ central:CBCentralManager,didConnect p:CBPeripheral){p.delegate=self;p.discoverServices(nil);if p==trainer {connected=true;status="Connected — discovering services"}}
 func centralManager(_ central:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?){lost(p)}
 func centralManager(_ central:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?){lost(p)}
 func lost(_ p:CBPeripheral){if p==trainer {trainer=nil;ready=false;connected=false;fault=true;cp=nil;pending=nil;started=false;power=nil;status="Trainer disconnected"};if p==heart {heart=nil;hr=nil}}
 func disconnect(){if let p=trainer {stop();central.cancelPeripheralConnection(p)}}
 func peripheral(_ p:CBPeripheral,didDiscoverServices error:Error?){for s in p.services ?? [] {log.append("\(p.name ?? "Device") service \(s.uuid)");p.discoverCharacteristics(nil,for:s)}}
 func peripheral(_ p:CBPeripheral,didDiscoverCharacteristicsFor s:CBService,error:Error?){for c in s.characteristics ?? [] {let u=c.uuid.uuidString;log.append("  \(u) properties \(c.properties.rawValue)");if ["2AD2","2A63","2A37","2AD9"].contains(u), c.properties.contains(.notify) || c.properties.contains(.indicate){p.setNotifyValue(true,for:c)};if p==trainer && u=="2AD9" && s.uuid==CBUUID(string:"1826") && c.properties.contains(.write){cp=c;if c.isNotifying {status="FTMS detected — request control when ready"}};if p==trainer && u=="2AD8" && c.properties.contains(.read){p.readValue(for:c)}};if p==trainer && cp==nil {status="Connected — no FTMS control point found yet"}}
 func peripheral(_ p:CBPeripheral,didUpdateNotificationStateFor c:CBCharacteristic,error:Error?){if p==trainer && c==cp && c.isNotifying {status="FTMS detected — request control when ready"}}
 func request(){guard cp?.isNotifying==true, pending==nil else{return};fault=false;send([0])}
 func send(_ bytes:[UInt8]){guard let p=trainer,let c=cp,pending==nil else{return};pending=bytes[0];sent=Date();p.writeValue(Data(bytes),for:c,type:.withResponse)}
 func start(){guard ready,!started else{return};send([7])}
 func target(_ watts:Int){guard ready,started,pending==nil,rangeKnown else{return};let w=max(minPower,min(maxPower,min(500,watts)));let safe=min(maxPower,min(500,minPower+(w-minPower)/max(1,increment)*max(1,increment)));let bits=UInt16(bitPattern:Int16(safe));send([5,UInt8(bits & 255),UInt8(bits >> 8)])}
 func stop(){guard let p=trainer,let c=cp,ready || started || pending != nil else{return};pending=nil;started=false;ready=false;p.writeValue(Data([8,1]),for:c,type:.withResponse);status="Stop requested — verify resistance decreases"}
 func check(){if pending != nil && Date().timeIntervalSince(sent)>4 {fault=true;status="Control response timed out";stop()};if connected && Date().timeIntervalSince(lastPower)>5 {power=nil;cadence=nil};if Date().timeIntervalSince(lastHR)>5 {hr=nil}}
 func peripheral(_ p:CBPeripheral,didWriteValueFor c:CBCharacteristic,error:Error?){if error != nil && c==cp {fault=true;status="Control write failed";stop()}}
 func peripheral(_ p:CBPeripheral,didUpdateValueFor c:CBCharacteristic,error:Error?){guard error==nil,let data=c.value else{return};let b=Array(data);func u16(_ i:Int)->Int?{guard i+1<b.count else{return nil};return Int(b[i])+Int(b[i+1])*256};func signed(_ i:Int)->Int?{u16(i).map{Int(Int16(bitPattern:UInt16($0)))}};switch c.uuid.uuidString {
 case "2AD8": if p==trainer,let lo=signed(0),let hi=signed(2),let inc=u16(4),lo>=0,lo<=hi,lo<=500,inc>0 {minPower=lo;maxPower=hi;increment=inc;rangeKnown=true}
 case "2AD9": guard p==trainer,b.count>=3,b[0]==128,b[1]==pending else{return};pending=nil;if b[2] != 1 {fault=true;status="Trainer rejected command \(b[1]) (\(b[2]))";stop();return};if b[1]==0 {ready=true;status=rangeKnown ? "ERG control granted" : "Control granted but power range unavailable"};if b[1]==7 {started=true};
 case "2A63": if p==trainer,let w=signed(2){power=w;lastPower=Date()}
 case "2A37": if p==heart,b.count>=2 {hr=(b[0]&1)==0 ? Int(b[1]) : u16(1);lastHR=Date()}
 case "2AD2": guard p==trainer,let f=u16(0) else{return};var i=2;if f&1==0{i+=2};if f&2 != 0{i+=2};if f&4 != 0 {cadence=u16(i).map{Double($0)/2};i+=2};if f&8 != 0{i+=2};if f&16 != 0{i+=3};if f&32 != 0{i+=2};if f&64 != 0,let w=signed(i){power=w;lastPower=Date()}
 default:break}}
}
struct Sample: Codable {let time:Date;let power:Int?;let cadence:Double?;let hr:Int?;let second:Int}
struct TextFile:FileDocument {static var readableContentTypes:[UTType]{[.xml,.plainText]};var text:String;init(_ t:String){text=t};init(configuration:ReadConfiguration)throws{text=""};func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:Data(text.utf8))}}
@main struct RideApp:App {var body:some Scene {WindowGroup {RideView()}}}
struct RideView:View {
 @StateObject var bt=Trainer(); @AppStorage("ftp") var ftp=300.0; @AppStorage("lt1") var lt1=220.0; @AppStorage("lt2") var lt2=280.0; @AppStorage("appearance") var appearance="System"; @State var steps=[Interval(seconds:120,low:0.4,high:0.4),Interval(seconds:120,low:0.5,high:0.5)]; @State var name="Easy connection test"; @State var elapsed=0; @State var running=false; @State var erg=false; @State var scale=100; @State var samples:[Sample]=[]; @State var importing=false; @State var exporting=false; @State var diagnostics=false; @State var settings=false; @State var message=""; @State var lastTarget = -1; @State var lastSend=Date.distantPast; @State var doc=TextFile(""); @State var filename="Ride.tcx"; @Environment(\.scenePhase) var phase
 let timer=Timer.publish(every:1,on:.main,in:.common).autoconnect()
 var total:Int{steps.reduce(0){$0+$1.seconds}};var current:(Interval,Int)?{var t=elapsed;for s in steps{if t<s.seconds{return(s,t)};t-=s.seconds};return nil};var target:Int{guard let (s,t)=current else{return 0};return Int(min(500,max(0,(s.low+(s.high-s.low)*Double(t)/Double(s.seconds))*ftp*Double(scale)/100)))}
 var carbs: Double {
  var grams: Double = 0
  let multiplier = ftp * Double(scale) / 100.0
  for step in steps {
   for second in 0..<step.seconds {
    let fraction = Double(second) / Double(step.seconds)
    let relativePower = step.low + (step.high - step.low) * fraction
    let watts = relativePower * multiplier
    let rate: Double = watts <= lt1 ? 45 : 60
    grams += rate / 3600.0
   }
  }
  return grams
 }
 func clock(_ s:Int)->String{String(format:"%02d:%02d:%02d",s/3600,s/60%60,s%60)}
 func pause(){running=false;bt.stop();UIApplication.shared.isIdleTimerDisabled=false;persist()}
 func persist(){if let data=try? JSONEncoder().encode(samples){try? data.write(to:URL.documentsDirectory.appendingPathComponent("last-ride.json"),options:.atomic)}}
 func tick(){bt.check();guard running else{return};if erg && (!bt.ready || bt.fault || !bt.connected || bt.power==nil){pause();message="ERG paused: connection, power or control unavailable. Verify trainer resistance.";return};if elapsed>=total{pause();return};if erg && !bt.started {return};if erg && bt.started && (target != lastTarget || Date().timeIntervalSince(lastSend)>10) && bt.pending==nil {bt.target(target);lastTarget=target;lastSend=Date()};samples.append(Sample(time:Date(),power:bt.power,cadence:bt.cadence,hr:bt.hr,second:elapsed));elapsed+=1;if elapsed%10==0{persist()};if elapsed>=total{pause()}}
 func tcx()->String{let iso=ISO8601DateFormatter();let date=iso.string(from:samples.first?.time ?? Date());let points=samples.map{s in "<Trackpoint><Time>\(iso.string(from:s.time))</Time>"+(s.hr.map{"<HeartRateBpm><Value>\($0)</Value></HeartRateBpm>"} ?? "")+(s.cadence.map{"<Cadence>\(Int($0))</Cadence>"} ?? "")+(s.power.map{"<Extensions><TPX xmlns=\"http://www.garmin.com/xmlschemas/ActivityExtension/v2\"><Watts>\($0)</Watts></TPX></Extensions>"} ?? "")+"</Trackpoint>"}.joined();return "<?xml version=\"1.0\"?><TrainingCenterDatabase xmlns=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2\"><Activities><Activity Sport=\"Biking\"><Id>\(date)</Id><Lap StartTime=\"\(date)\"><TotalTimeSeconds>\(samples.count)</TotalTimeSeconds><DistanceMeters>0</DistanceMeters><Calories>0</Calories><Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod><Track>\(points)</Track></Lap></Activity></Activities></TrainingCenterDatabase>"}
 @ViewBuilder var connectionHeader: some View {
 HStack{Text(bt.status).font(.headline)
 Spacer()
 Button("Scan Bluetooth"){bt.scan()}.disabled(running)
 Button("Disconnect"){pause()
 bt.disconnect()}.disabled(!bt.connected)
 Button("Diagnostics"){diagnostics=true}}
 }
 @ViewBuilder var deviceList: some View {
 ForEach(bt.devices,id:\.identifier){p in HStack{Text(p.name ?? p.identifier.uuidString)
 Spacer()
 Button("Trainer"){bt.connect(p)}.disabled(running || bt.connected)
 Button("Heart rate"){bt.connect(p,heartRate:true)}.disabled(running)}}
 }
 @ViewBuilder var ergControls: some View {
 HStack{Button("Request ERG control"){bt.request()}.disabled(running || bt.cp==nil || bt.ready)
 Toggle("ERG mode",isOn:$erg).disabled(running)
 Text(bt.ready && bt.rangeKnown ? "Control available" : "Manual mode available").foregroundStyle(.secondary)}
 }
 @ViewBuilder var workoutTitle: some View {
 Text(name).font(.largeTitle.bold())
 }
 @ViewBuilder var metrics: some View {
 LazyVGrid(columns:[GridItem(.adaptive(minimum:180))],spacing:12){metric("Power",bt.power.map{"\($0) W"} ?? "—")
 metric("Target","\(target) W")
 metric("Cadence",bt.cadence.map{String(format:"%.0f rpm",$0)} ?? "—")
 metric("Heart rate",bt.hr.map{"\($0) bpm"} ?? "—")
 metric("Elapsed",clock(elapsed))
 metric("Interval left",clock(current.map{$0.0.seconds-$0.1} ?? 0))}
 }
 var profile: some View {
  Chart {
   ForEach(Array(steps.enumerated()), id: \.offset) { item in
    let start = steps.prefix(item.offset).reduce(0) { $0 + $1.seconds }
    let step = item.element
    let startMinutes = Double(start) / 60.0
    let endMinutes = Double(start + step.seconds) / 60.0
    let watts = (step.low + step.high) / 2.0 * ftp * Double(scale) / 100.0
    RectangleMark(xStart: .value("Start", startMinutes), xEnd: .value("End", endMinutes), yStart: .value("Zero", 0.0), yEnd: .value("Target", watts)).foregroundStyle(.blue.opacity(0.5))
   }
   RuleMark(x: .value("Elapsed", Double(elapsed) / 60.0)).foregroundStyle(.orange)
  }.frame(height: 200)
 }
 @ViewBuilder var fuelPanel: some View {
 ProgressView(value:Double(elapsed),total:Double(max(1,total)))
 Text("Fuelling target: \(Int(carbs.rounded())) g • 45 g/h easy, 60 g/h above LT1")
 if running && elapsed>0 && elapsed%900<30{Text("Fuelling reminder — take your scheduled carbohydrates").foregroundStyle(.orange).font(.headline)}
 }
 @ViewBuilder var rideControls: some View {
 HStack{Button("−5% "){scale=max(50,scale-5)}
 Text("\(scale)%")
 Button("+5%"){scale=min(120,scale+5)}
 Spacer()
 Button(running ? "Pause / stop ERG" : "Start / resume"){if running{pause()}else{guard elapsed<total else{return}
 if erg{guard bt.ready,bt.rangeKnown,bt.power != nil else {message="ERG not ready. Request control and pedal first."
 return}
 bt.start()}
 lastTarget = -1
 running=true
 UIApplication.shared.isIdleTimerDisabled=true}}.buttonStyle(.borderedProminent)
 Button("Finish",role:.destructive){pause()}.disabled(!running)
 Button("Reset",role:.destructive){pause()
 elapsed=0
 samples=[]
 persist()}.disabled(running)}
 }
 @ViewBuilder var fileControls: some View {
 HStack{Button("Import ZWO"){importing=true}.disabled(running || !samples.isEmpty)
 Button("Export TCX"){doc=TextFile(tcx())
 filename="CyclePlanRide.tcx"
 exporting=true}.disabled(running || samples.isEmpty)
 Button("Recover last recording"){if let data=try? Data(contentsOf:URL.documentsDirectory.appendingPathComponent("last-ride.json")),let old=try? JSONDecoder().decode([Sample].self,from:data){samples=old
 elapsed=old.count
 message="Recording recovered — export TCX before starting another workout."}}.disabled(running || !samples.isEmpty)
 Spacer()}
 }
 @ViewBuilder var footer: some View {
 Text(message).foregroundStyle(.orange)
 Text("If resistance does not decrease after stopping, stop pedalling and disconnect or power off the trainer according to its manual.").font(.caption).foregroundStyle(.secondary)
 }
 var diagnosticsPanel: some View { NavigationStack{ScrollView{Text(bt.log.joined(separator:"\n")).font(.system(.caption,design:.monospaced)).textSelection(.enabled).padding()}.navigationTitle("Bluetooth diagnostics").toolbar{Button("Copy"){UIPasteboard.general.string=bt.log.joined(separator:"\n")};Button("Done"){diagnostics=false}}} }
 var settingsPanel: some View { NavigationStack{Form{TextField("ZWO FTP",value:$ftp,format:.number);TextField("LT1 watts",value:$lt1,format:.number);TextField("LT2 watts",value:$lt2,format:.number);Picker("Appearance",selection:$appearance){ForEach(["System","Light","Dark"],id:\.self){Text($0)}}}.navigationTitle("Settings").toolbar{Button("Done"){ftp=min(500,max(50,ftp));lt1=min(500,max(1,lt1));lt2=min(500,max(lt1,lt2));settings=false}}}} 
 var body: some View {
 NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 20) {
connectionHeader
deviceList
ergControls
workoutTitle
metrics
profile
fuelPanel
rideControls
fileControls
footer
 }.padding() }.navigationTitle("CyclePlan Ride").toolbar { Button("Settings") { settings = true }.disabled(running) } }
 .preferredColorScheme(appearance=="Dark" ? .dark : appearance=="Light" ? .light : nil).onReceive(timer){_ in tick()}.onChange(of:phase){_,p in if p != .active && running{pause()}}.fileImporter(isPresented:$importing,allowedContentTypes:[UTType(filenameExtension:"zwo") ?? .xml,.xml,.data]){result in do{let url=try result.get();let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}};let data=try Data(contentsOf:url);let parser=XMLParser(data:data);let d=WorkoutParser();parser.delegate=d;guard parser.parse(),!d.invalid,!d.steps.isEmpty,d.steps.reduce(0,{$0+$1.seconds})<=43200 else{message="Unsupported or invalid workout";return};steps=d.steps;name=url.deletingPathExtension().lastPathComponent;elapsed=0;message="Workout imported"}catch{message=error.localizedDescription}}.fileExporter(isPresented:$exporting,document:doc,contentType:filename.hasSuffix("tcx") ? (UTType(filenameExtension:"tcx") ?? .xml) : .plainText,defaultFilename:filename){r in if case .failure(let e)=r{message=e.localizedDescription}}.sheet(isPresented: $diagnostics) { diagnosticsPanel }
 .sheet(isPresented: $settings) { settingsPanel }
 }
 func metric(_ label:String,_ value:String)->some View{VStack(alignment:.leading){Text(label).foregroundStyle(.secondary);Text(value).font(.system(size:36,weight:.bold,design:.rounded)).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading).padding().background(.thinMaterial,in:RoundedRectangle(cornerRadius:12))}
}
