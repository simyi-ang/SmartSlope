// Cross-platform experiment page; browser downloads use a separate adapter.
import 'csv_download.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_page.dart';

const testCases=<String>[
  '01 · Dry stable model — green light and open barrier',
  '02 · Simulated rain — wetness readings change',
  '03 · Tilt / vibration — motion event captured',
  '04 · High-risk combination — red, buzzer, voice and closed barrier',
  '05 · Warning-level case — yellow and intermittent alert',
  '06 · Wi-Fi / backend lost — OFFLINE and local fallback',
  '07 · Missing sensor — FAULT instead of Normal',
];

class ExperimentRunsPage extends StatefulWidget {
  const ExperimentRunsPage({super.key,required this.rows});
  final List<Map<String,dynamic>> rows;
  @override State<ExperimentRunsPage> createState()=>_ExperimentRunsPageState();
}
class _ExperimentRunsPageState extends State<ExperimentRunsPage> {
  Future<List<Map<String,dynamic>>>? future;
  final scenario=TextEditingController(text:'Controlled dry/wet slope');
  bool busy=false;String? error;
  @override void initState(){super.initState();reload();}
  @override void dispose(){scenario.dispose();super.dispose();}
  void reload(){future=Supabase.instance.client.from('experiment_runs').select().eq('device_id','smartslope-01')
    .order('started_at',ascending:false).limit(40).then((x)=>List<Map<String,dynamic>>.from(x));}
  Future<void> start()async{
    final latest=widget.rows.isEmpty?null:widget.rows.first;
    final updated=DateTime.tryParse('${latest?['created_at']??''}');
    final valid=updated!=null&&DateTime.now().difference(updated).inSeconds<=45;
    const keys=['soil_pct','rain_pct','vib_last_60s','tilt_deg'];
    if(!valid || latest==null || keys.any((k)=>latest[k] is! num)){
      setState(()=>error='Start a controlled experiment only with FRESH soil, rain, vibration and MPU6050 tilt readings.');return;
    }
    final user=Supabase.instance.client.auth.currentUser;
    if(user==null){setState(()=>error='Please sign in first.');return;}
    setState((){busy=true;error=null;});
    try{
      final now=DateTime.now().toUtc();
      await Supabase.instance.client.from('experiment_runs').insert({
        'device_id':'smartslope-01','started_by':user.id,'started_at':now.toIso8601String(),
        'target_due_at':now.add(const Duration(minutes:10)).toIso8601String(),
        'source_reading_id':latest['id'],
        'soil_pct':latest['soil_pct'],'rain_pct':latest['rain_pct'],'tilt_t0_deg':latest['tilt_deg'],
        'vib_last_60s':latest['vib_last_60s'],'scenario':scenario.text.trim().isEmpty?'controlled experiment':scenario.text.trim(),
        'status':'RUNNING',
      });
      if(mounted)setState(reload);
    }catch(e){if(mounted)setState(()=>error='Cannot save run: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> capture(Map<String,dynamic> run)async{
    final due=DateTime.tryParse('${run['target_due_at']}');
    if(due==null || DateTime.now().isBefore(due)){
      setState(()=>error='The full 10-minute interval must elapse before taking the t+10 target.');return;
    }
    setState((){busy=true;error=null;});
    try{
      final end=due.add(const Duration(seconds:60));
      final actual=await Supabase.instance.client.from('slope_readings').select('id,created_at,tilt_deg')
          .eq('device_id','smartslope-01').gte('created_at',due.toIso8601String())
          .lte('created_at',end.toIso8601String()).not('tilt_deg','is',null)
          .order('created_at',ascending:true).limit(1).maybeSingle();
      if(actual==null||actual['tilt_deg'] is! num)throw StateError('No real tilt sample in the first 60 seconds after t+10. Run stays incomplete; do not invent the target.');
      await Supabase.instance.client.from('experiment_runs').update({
        'actual_t10_deg':actual['tilt_deg'],'completed_at':actual['created_at'],'status':'COMPLETED',
      }).eq('id',run['id']).eq('status','RUNNING');
      if(mounted)setState(reload);
    }catch(e){if(mounted)setState(()=>error='$e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  void downloadCompletedCsv(List<Map<String,dynamic>> all){
    final finished=all.where((r)=>r['status']=='COMPLETED'&&r['actual_t10_deg'] is num).toList();
    const cols=['id','started_at','soil_pct','rain_pct','tilt_t0_deg','vib_last_60s','actual_t10_deg'];
    String escape(dynamic value){
      final raw = value == null ? '' : value.toString();
      final cleaned = raw.replaceAll('"','""');
      final unsafe = RegExp(r'^[=+@\-\t\r]').hasMatch(cleaned);
      final safe = unsafe ? "'$cleaned" : cleaned;
      return '"$safe"';
    }
    final lines=<String>[cols.join(','),for(final r in finished)cols.map((k)=>escape(r[k])).join(',')];
    downloadTrainingCsv(lines.join('\r\n'));
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,s){
    final rows=s.data??[];
    return ListView(padding:const EdgeInsets.all(16),children:[
      DashboardPanel(title:'Controlled 10-Minute Experiment Logger',subtitle:'Capture four real sensor inputs at t=0 and actual MPU6050 tilt at t+10',child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        TextField(controller:scenario,decoration:const InputDecoration(labelText:'Experiment scenario',border:OutlineInputBorder())),
        const SizedBox(height:10),
        Wrap(spacing:9,runSpacing:7,children:[
          FilledButton.icon(onPressed:busy?null:start,icon:const Icon(Icons.fiber_manual_record),label:const Text('Start real 10-minute run')),
          OutlinedButton.icon(onPressed:rows.any((r)=>r['status']=='COMPLETED')?()=>downloadCompletedCsv(rows):null,icon:const Icon(Icons.download_outlined),label:const Text('Download completed training CSV')),
        ]),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:SelectableText(error!,style:const TextStyle(color:Colors.deepOrange))),
        const SizedBox(height:8),const Text('The system stores sensor inputs at t=0 and requires a timestamped measured tilt at t+10. It does not fake values while the ESP32 is switched off.',style:TextStyle(color:Color(0xFF77798D),fontSize:12)),
      ])),
      const SizedBox(height:12),
      DashboardPanel(title:'Recorded experiment runs',subtitle:'Use completed rows as labelled training data for python/train_mlr.py',child:Column(children:[
        if(s.hasError)Text('Could not load experiments: ${s.error}'),
        if(rows.isEmpty)const Text('No controlled experiments recorded.'),
        for(final r in rows.take(30))Padding(padding:const EdgeInsets.only(bottom:9),child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFF7F4FC),borderRadius:BorderRadius.circular(10)),child:Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Run #${r['id']} · ${r['status']}',style:const TextStyle(fontWeight:FontWeight.w800)),
            Text('${r['scenario']} · started ${displayTime(r['started_at'])} · target ${displayTime(r['target_due_at'])}',style:const TextStyle(fontSize:11,color:Color(0xFF77798D))),
            Text('Soil ${r['soil_pct']??'—'}%, rain ${r['rain_pct']??'—'}%, vib ${r['vib_last_60s']??'—'}, tilt ${r['tilt_t0_deg']??'—'}° → actual t+10 ${r['actual_t10_deg']??'PENDING'}',style:const TextStyle(fontSize:11)),
          ])),if(r['status']=='RUNNING')OutlinedButton(onPressed:busy?null:()=>capture(r),child:const Text('Match actual t+10')),
        ]))),
      ])),
    ]);
  });
}

class ValidationTestsPage extends StatefulWidget {
  const ValidationTestsPage({super.key,required this.latest});
  final Map<String,dynamic>? latest;
  @override State<ValidationTestsPage> createState()=>_ValidationTestsPageState();
}
class _ValidationTestsPageState extends State<ValidationTestsPage> {
  Future<List<Map<String,dynamic>>>? future;
  final observed=TextEditingController(),notes=TextEditingController(),delay=TextEditingController();
  int current=1;bool passed=false,busy=false;String? error;
  @override void initState(){super.initState();reload();}
  @override void dispose(){observed.dispose();notes.dispose();delay.dispose();super.dispose();}
  void reload(){future=Supabase.instance.client.from('test_evidence').select().eq('device_id','smartslope-01').order('tested_at',ascending:false).limit(80).then((r)=>List<Map<String,dynamic>>.from(r));}
  Future<void> save()async{
    if(observed.text.trim().isEmpty){setState(()=>error='Please record an actual observed result before saving evidence.');return;}
    final uid=Supabase.instance.client.auth.currentUser?.id;
    if(uid==null){setState(()=>error='Sign in to save test evidence.');return;}
    setState((){busy=true;error=null;});
    try{
      await Supabase.instance.client.from('test_evidence').insert({
        'device_id':'smartslope-01','case_number':current,
        'expected_result':testCases[current-1], 'observed_result':observed.text.trim(),
        'passed':passed, 'source_reading_id':widget.latest?['id'],
        'warning_delay_ms':int.tryParse(delay.text.trim()),
        'notes':notes.text.trim(), 'tested_by':uid,
      });
      observed.clear();delay.clear();notes.clear();
      if(mounted)setState(reload);
    }catch(e){if(mounted)setState(()=>error='Could not save evidence: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,s){
    final rows=s.data??[];
    final cases=rows.map((r)=>r['case_number']).toSet();
    return ListView(padding:const EdgeInsets.all(16),children:[
      DashboardPanel(title:'Seven Proposal Validation Tests',subtitle:'Expected vs actual evidence · measure warning delay and verify actuator commands',child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${cases.length} / 7 scenarios have at least one evidence record',style:const TextStyle(fontWeight:FontWeight.w800)),
        const SizedBox(height:10),for(int i=0;i<7;i++)Padding(padding:const EdgeInsets.only(bottom:7),child:Row(children:[
          Icon(cases.contains(i+1)?Icons.check_circle_outline:Icons.radio_button_unchecked,size:17,color:cases.contains(i+1)?Colors.green:Colors.grey),const SizedBox(width:9),
          Expanded(child:Text(testCases[i],style:const TextStyle(fontSize:12))),
        ])),
      ])),const SizedBox(height:12),
      DashboardPanel(title:'Record an observed test result',subtitle:'A pass/fail result is manually verified; the app never assumes hardware responded.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        DropdownButton<int>(value:current,isExpanded:true,items:[for(int i=0;i<7;i++)DropdownMenuItem(value:i+1,child:Text(testCases[i],overflow:TextOverflow.ellipsis))],onChanged:(n){if(n!=null)setState(()=>current=n);}),
        const SizedBox(height:10),TextField(controller:observed,maxLines:3,decoration:const InputDecoration(labelText:'Actual observed result / evidence',border:OutlineInputBorder())),
        const SizedBox(height:9),TextField(controller:delay,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Warning delay (milliseconds, if measured)',border:OutlineInputBorder())),
        const SizedBox(height:9),TextField(controller:notes,maxLines:2,decoration:const InputDecoration(labelText:'Test conditions, photo/event reference and notes',border:OutlineInputBorder())),
        SwitchListTile(title:const Text('Pass · expected behaviour was verified'),value:passed,onChanged:(v)=>setState(()=>passed=v)),
        Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:busy?null:save,icon:const Icon(Icons.save),label:const Text('Save test evidence'))),
        if(error!=null)SelectableText(error!,style:const TextStyle(color:Colors.deepOrange)),
      ])),const SizedBox(height:12),
      DashboardPanel(title:'Evidence history',child:Column(children:[
        if(s.hasError)Text('Could not load test evidence: ${s.error}'),
        if(rows.isEmpty)const Text('No test evidence yet.'),
        for(final r in rows.take(25))ListTile(dense:true,leading:Icon(r['passed']==true?Icons.check_circle:Icons.cancel,color:r['passed']==true?Colors.green:Colors.deepOrange),
          title:Text('Test ${r['case_number']} · ${displayTime(r['tested_at'])} · delay ${r['warning_delay_ms']??'—'} ms'),
          subtitle:Text('${r['observed_result']??''}',maxLines:3,overflow:TextOverflow.ellipsis)),
      ])),
    ]);
  });
}
