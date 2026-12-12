import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_page.dart';
import 'smartslope_operations.dart';

/// Manual calibration evidence; values are captured from actual current rows.
/// This page does NOT silently reconfigure the ESP32 hardware.
class SensorCalibrationPage extends StatefulWidget {
  const SensorCalibrationPage({super.key,required this.latest,required this.history});
  final Map<String,dynamic> latest;
  final List<Map<String,dynamic>> history;
  @override State<SensorCalibrationPage> createState()=>_SensorCalibrationPageState();
}
class _SensorCalibrationPageState extends State<SensorCalibrationPage> {
  late Future<String> userRole;
  late Future<List<Map<String,dynamic>>> historyFuture;
  late Future<Map<String,dynamic>?> thresholdsFuture;
  late Future<Map<String,dynamic>?> outputFuture;
  bool saving=false;
  @override void initState(){super.initState();reload();}
  void reload(){
    userRole=SmartSlopeOperations.myRole();
    historyFuture=SmartSlopeOperations.calibrations();
    thresholdsFuture=SmartSlopeOperations.thresholds();
    outputFuture=SmartSlopeOperations.latestOutputTest();
  }
  void refresh(){setState(reload);}
  Future<void> calibration(String sensor,String condition,String key) async {
    if(smartslopeOffline(widget.latest)){
      inform('Sensor is offline. A current physical reference reading is required.');return;
    }
    final raw=widget.latest[key];
    if(raw is! num){inform('No measured $key available. Check ESP32 firmware.');return;}
    final note=TextEditingController();
    final confirm=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('Record $sensor · $condition'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Current $key: $raw'),
        const SizedBox(height:8),
        Text('Physically place the sensor in the $condition reference condition before saving.'),
        TextField(controller:note,decoration:const InputDecoration(labelText:'Physical test notes')),
        const SizedBox(height:8),
        const Text('This logs evidence; changing ESP32 calibration coefficients requires '
          'firmware integration and a supervised hardware test.',style:TextStyle(fontSize:11)),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Capture actual value'))]));
    if(confirm!=true){note.dispose();return;}
    setState(()=>saving=true);
    try{
      await SmartSlopeOperations.recordCalibration(sensor:sensor,condition:condition,
        measured:raw, note:note.text.trim());
      inform('Actual $sensor calibration reference recorded.');refresh();
    }catch(e){inform('Cannot save calibration: $e');}
    finally{note.dispose();if(mounted)setState(()=>saving=false);}
  }
  void inform(String msg){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg)));}
  Future<void> thresholds(Map<String,dynamic>? existing) async {
    final warning=TextEditingController(text:'${existing?['tilt_warning_deg']??3}');
    final high=TextEditingController(text:'${existing?['tilt_high_deg']??5}');
    final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Change prototype tilt thresholds'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:warning,keyboardType:TextInputType.number,
          decoration:const InputDecoration(labelText:'WARNING at tilt ≥ degrees')),
        TextField(controller:high,keyboardType:TextInputType.number,
          decoration:const InputDecoration(labelText:'HIGH RISK at tilt ≥ degrees')),
        const SizedBox(height:8),
        const Text('Changes are audited. The ESP32 must read this table and apply the '
          'same thresholds in its firmware; saving here alone does not change local GPIO controls.',
          style:TextStyle(fontSize:11)),
      ]),actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Save revision')),
      ]));
    if(confirmed==true){
      final w=double.tryParse(warning.text),h=double.tryParse(high.text);
      if(w==null||h==null){inform('Enter valid numbers');}
      else {
        try { await SmartSlopeOperations.setThresholds(w,h); inform('Threshold revision logged'); refresh(); }
        catch(e) { inform('Not saved: $e'); }
      }
    }
    warning.dispose();high.dispose();
  }
  Future<void> testOutput(String target) async {
    final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('Request $target physical test?'),
      content:const Text('Admin-only supervised bench test. Clear the test area first. '
        'This only queues a 15-second command. It does not prove firmware executed it. '
        'The ESP32 must verify safe conditions and explicitly acknowledge the result.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Queue supervised test'))]));
    if(yes!=true)return;
    try{final id=await SmartSlopeOperations.testOutput(target);
      inform('Test command #$id queued; await explicit ESP32 ACK.');refresh();}
    catch(e){inform('Test rejected: $e');}
  }
  Widget area(String title, Widget body)=>Card(child:Padding(padding:const EdgeInsets.all(17),child:
    Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w800)),
      const SizedBox(height:11),body,
    ])));
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Calibration, Thresholds & Output Tests'),actions:[
      IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1150),
      child:ListView(padding:const EdgeInsets.all(16),children:[
        OutlinedButton.icon(icon:const Icon(Icons.camera_alt_outlined),label:const Text('Re-capture dry camera baseline'),onPressed:()async{
          try{
            await Supabase.instance.client.rpc('request_camera_baseline',params:{'p_device':widget.latest['device_id']??'smartslope-01'});
            inform('Requested. The next frame with fresh, dry, level sensor readings will become the baseline.');
          }catch(_){inform('Baseline request failed. Check operator access and migration 16.');}
        }),

        const Text('Data Integrity & Hardware Calibration',style:TextStyle(fontSize:24,fontWeight:FontWeight.w900)),
        const SizedBox(height:7),
        Text('Latest reading: ${displayTime(widget.latest['created_at'])} · '
          'Device: ${smartslopeCondition(widget.latest)}',style:const TextStyle(color:Colors.grey)),
        const SizedBox(height:12),
        FutureBuilder<String>(future:userRole,builder:(context,s){
          final role=s.data??'viewer';
          return area('1. Record measured calibration references',Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Your role: $role. Ensure the hardware is in the stated physical condition.',
              style:const TextStyle(fontSize:12)),
            const SizedBox(height:9),
            Wrap(spacing:8,runSpacing:8,children:[
              for(final t in [
                ('SOIL','DRY','soil_raw','Dry soil'),
                ('SOIL','SOAKED','soil_raw','Wet soil'),
                ('RAIN','DRY','rain_raw','Dry rain plate'),
                ('RAIN','SOAKED','rain_raw','Wet rain plate'),
                ('MPU6050','LEVEL','tilt_deg','Level tilt reference'),
                ('SW420','CHECK','vib_last_60s','Vibration check'),
                ('DHT11','CHECK','temperature','Temperature check'),
              ])OutlinedButton(onPressed:role=='viewer'||saving?null:()=>calibration(t.$1,t.$2,t.$3),
                child:Text('${t.$4} · ${widget.latest[t.$3]??'N/A'}')),
            ]),
            const SizedBox(height:8),
            FutureBuilder<List<Map<String,dynamic>>>(future:historyFuture,builder:(context,ss){
              if(ss.hasError)return Text('Calibration log unavailable: ${ss.error}');
              final data=ss.data??[];
              return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                const Text('Recorded evidence',style:TextStyle(fontWeight:FontWeight.w700)),
                if(data.isEmpty)const Text('No physical calibration recorded yet.'),
                for(final row in data.take(7))Text(
                  '${row['sensor']} · ${row['reference_condition']} = ${row['measured_raw']}  · ${displayTime(row['measured_at'])}',
                  style:const TextStyle(fontSize:11)),
              ]);
            }),
          ]));
        }),
        FutureBuilder<Map<String,dynamic>?>(future:thresholdsFuture,builder:(context,s){
          final t=s.data;
          return FutureBuilder<String>(future:userRole,builder:(context,rs)=>
            area('2. Versioned demonstration thresholds',Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Warning: ≥ ${t?['tilt_warning_deg']??'unknown'}°   ·   '
                'High risk: ≥ ${t?['tilt_high_deg']??'unknown'}°'),
              const SizedBox(height:6),
              Text('Last change: ${displayTime(t?['changed_at'])}',style:const TextStyle(fontSize:11)),
              OutlinedButton.icon(onPressed:rs.data=='admin'?()=>thresholds(t):null,
                icon:const Icon(Icons.tune),label:const Text('Admin: revise thresholds')),
              const Text('Hardware and all rule paths must agree; a database value alone '
                'does not update local ESP32 warning thresholds.',style:TextStyle(fontSize:11,color:Colors.grey)),
            ])));
        }),
        FutureBuilder<String>(future:userRole,builder:(context,rs)=>area('3. Admin-only physical output tests',Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Only when the ESP32 is online, healthy, and the current risk is NORMAL.'),
          Wrap(spacing:9,children:[
            OutlinedButton.icon(onPressed:rs.data=='admin'?()=>testOutput('BARRIER'):null,
              icon:const Icon(Icons.sensor_door),label:const Text('Request barrier test')),
            OutlinedButton.icon(onPressed:rs.data=='admin'?()=>testOutput('LIGHT'):null,
              icon:const Icon(Icons.traffic),label:const Text('Request light test')),
          ]),
          FutureBuilder<Map<String,dynamic>?>(future:outputFuture,builder:(context,s){
            final t=s.data;
            return Text('Latest command: ${t==null?'None':'#${t['id']} · ${t['state']} · '
                'Response ${t['measured_delay_ms']??'not reported'} ms'}',
              style:const TextStyle(fontSize:12));
          }),
        ]))),
      ]))),
  );
}
