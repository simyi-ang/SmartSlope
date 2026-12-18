import 'telemetry_quality.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'ai_assessment.dart';
import 'ai_engine.dart';
import 'dashboard_page.dart';
import 'incident_evidence_service.dart';
import 'incident_evidence_dialog.dart';
import 'slope_twin_view.dart';
import 'gps_map_view.dart';
import 'smartslope_operations.dart';
import 'weather_pre_warning.dart';

// Real-data-only command dashboard in the visual language of the supplied mockup.
// NEVER render fabricated counts, GPS fixes, prediction scores or camera feeds.
const _lavender = Color(0xFF7759D9);
const _ink = Color(0xFF29283B);
const _muted = Color(0xFF7D8295);
const _green = Color(0xFF2FA97E);
const _amber = Color(0xFFE4A233);
const _red = Color(0xFFDE546C);

class CommandDashboardPage extends StatefulWidget {
  const CommandDashboardPage({super.key, required this.rows, this.aiAssessment,
    this.onOpenTwin, this.onOpenReports, this.onOpenAi});
  final List<Map<String,dynamic>> rows;
  final Map<String,dynamic>? aiAssessment;
  final VoidCallback? onOpenTwin;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenAi;
  @override
  State<CommandDashboardPage> createState() => _CommandDashboardPageState();
}

class _CommandDashboardPageState extends State<CommandDashboardPage> {
  final evidence = IncidentEvidenceService();
  late Future<Map<String,dynamic>> extra;
  Timer? refresh;
  @override
  void initState(){super.initState(); extra = loadExtra(); refresh = Timer.periodic(const Duration(seconds: 40), (_){if(mounted)setState(() { extra = loadExtra(); });});}
  @override
  void dispose(){refresh?.cancel();super.dispose();}

  Future<Map<String,dynamic>> loadExtra() async {
    final client = Supabase.instance.client;
    Future<Map<String,dynamic>?> last(String t, String order) async {
      try {return await client.from(t).select().eq('device_id','smartslope-01').order(order,ascending:false).limit(1).maybeSingle();}
      catch (_) {return null;}
    }
    final res = await Future.wait<dynamic>([
      evidence.loadIncidents('smartslope-01'),
      last('gps_logs','created_at'),
      last('camera_info','updated_at'),
      last('actuator_states','recorded_at'),
      last('mlr_models','trained_at'),
      last('tilt_predictions','issued_at'),
      SmartSlopeOperations.cases().catchError((_) => <Map<String,dynamic>>[]),
    ]);
    return {'events':res[0], 'gps':res[1], 'camera':res[2], 'actuator':res[3], 'model':res[4], 'prediction':res[5], 'cases':res[6]};
  }
  Map<String,dynamic> get current => widget.rows.isEmpty ? const {} : widget.rows.first;
  bool get offline => smartslopeOffline(current);
  bool get fault => widget.rows.isNotEmpty && (current['sensor_status'] != 'OK' ||
      sensorFields.keys.any((field) => validMeasurement(field, current[field]) == null));
  String get aiRisk => offline ? 'UNAVAILABLE' : SmartSlopeAiStatus.level(widget.aiAssessment);
  String get deviceRisk => offline ? 'OFFLINE' : (fault ? 'FAULT' : '${current['risk_level']??'UNKNOWN'}'.toUpperCase());
  Color riskTone(String s) => s=='HIGH_RISK'||s=='DANGER'?_red:s=='WARNING'?_amber:s=='NORMAL'?_green:_muted;

  void openDetail(String kind,String id,String type,List<SlopeIncident> items){
    SlopeIncident? match;
    if(kind=='event'){
      for(final item in items){if('${item.id}'==id&&item.type==type){match=item;break;}}
    }
    showDialog<void>(context:context, builder:(_)=>IncidentEvidenceDialog(
      deviceId:'smartslope-01', latest:current, incident:match,markerId:id));
  }
  Widget surface({required Widget child,EdgeInsets? padding, Color? bg}) => Container(
    padding: padding??const EdgeInsets.all(14),
    decoration:BoxDecoration(color:bg??Colors.white,borderRadius:BorderRadius.circular(17),border:Border.all(color:const Color(0xFFEDE9F8))),
    child:child);
  Widget heading(String name, IconData icon,{String? hint,Widget? trailing})=>Row(children:[
    Icon(icon,color:_lavender,size:18),const SizedBox(width:7),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(name,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:15,color:_ink)),
      if(hint!=null)Text(hint,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:10)),
    ])),if(trailing!=null)trailing]);
  Widget kpi(IconData icon,String label,String value,{String? detail,Color tone=_lavender})=>surface(padding:const EdgeInsets.all(12),child:Row(children:[
    Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:tone.withValues(alpha:.09),borderRadius:BorderRadius.circular(12)),child:Icon(icon,color:tone,size:22)),
    const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:11)),
      Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:tone)),
      if(detail!=null)Text(detail,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:10)),
    ]))]));

  Widget monitoring() {
    final row=current;
    final metrics=<({String key,String title,String unit, IconData icon})>[
      (key:'soil_pct',title:'Soil moisture',unit:'%',icon:Icons.water_drop_outlined),
      (key:'rain_pct',title:'Rain plate',unit:'%',icon:Icons.cloud_outlined),
      (key:'vib_last_60s',title:'Vibration / 60s',unit:'',icon:Icons.graphic_eq),
      (key:'tilt_deg',title:'Tilt angle',unit:'°',icon:Icons.screen_rotation_outlined),
      (key:'accel_x_g',title:'MPU6050 X',unit:' g',icon:Icons.show_chart),
      (key:'accel_y_g',title:'MPU6050 Y',unit:' g',icon:Icons.show_chart),
      (key:'accel_z_g',title:'MPU6050 Z',unit:' g',icon:Icons.show_chart),
      (key:'temperature',title:'Temperature',unit:'°C',icon:Icons.thermostat),
      (key:'humidity',title:'Humidity',unit:'%',icon:Icons.water_outlined),
    ];
    return surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      heading('Live sensor monitoring',Icons.sensors,hint:offline?'Historical values · sensor offline':'Latest device values'),
      const SizedBox(height:11),
      for(final m in metrics)Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[
        Icon(m.icon,color:_lavender,size:16),const SizedBox(width:7),
        Expanded(child:Text(m.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:11))),
        Text(displayValue(row[m.key],m.unit,digits: m.key.startsWith('accel')?3:1),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:11,color:_ink)),
      ])),const Spacer(),
      const Divider(color:Color(0xFFF1EDF9)),
      Row(children:[Icon(offline?Icons.wifi_off:Icons.circle,color:offline?_red:_green,size:14),const SizedBox(width:7),
        Expanded(child:Text(offline?'OFFLINE · data older than 45 seconds':'Live timestamp: ${displayTime(row['created_at'])}',style:const TextStyle(fontSize:10,fontWeight:FontWeight.w700,color:_muted)))]),
    ]));
  }

  Widget rightPanels(Map<String,dynamic> ext,List<SlopeIncident> events){
    final gps=ext['gps'] as Map<String,dynamic>?;
    final camera=ext['camera'] as Map<String,dynamic>?;
    return Column(children:[
      Expanded(flex:10,child:surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        heading('Site map · GPS',Icons.map_outlined,hint:'Only real device coordinates are plotted'),
        const SizedBox(height:8),
        Expanded(child:GpsMapView(gps:gps)),
        if(gps?['fix']!=true)const Padding(padding:EdgeInsets.only(top:6),child:Text('GPS fix unavailable — map does not assume a location.',style:TextStyle(color:_muted,fontSize:10))),
      ]))),const SizedBox(height:10),
      Expanded(flex:10,child:surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        heading('Recent events',Icons.notifications_active_outlined,hint:'Recorded in Supabase'),
        const SizedBox(height:7),
        Expanded(child:events.isEmpty?const Center(child:Text('No accessible event records',style:TextStyle(color:_muted,fontSize:11))):ListView.builder(
          itemCount:math.min(5,events.length),itemBuilder:(context,i){final e=events[i];return InkWell(
            onTap:()=>openDetail('event','${e.id}',e.type,events),
            child:Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
              Icon(e.type=='high_risk'?Icons.error_outline:Icons.warning_amber_rounded,size:17,color:e.type=='high_risk'?_red:_amber),
              const SizedBox(width:7), Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(e.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:11)),
                Text(displayTime(e.startedAt),style:const TextStyle(color:_muted,fontSize:9)),
              ])),const Icon(Icons.chevron_right,size:15,color:_muted)])));
          })),
        Padding(padding:const EdgeInsets.only(top:6),child:Text(camera==null?'Camera: not configured':'Camera: URL registered · online not verified',style:const TextStyle(color:_muted,fontSize:10))),
      ]))),
    ]);
  }

  Widget trendBox(String name,String key,{Color tone=_lavender, String? unit})=>
    surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(name,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:12,color:_ink)),
      const SizedBox(height:3),Text('Recorded samples · ${unit??'sensor units'}',style:const TextStyle(color:_muted,fontSize:10)),
      const SizedBox(height:10),Expanded(child:_TrendChart(rows:widget.rows,keys:[key],colors:[tone])),
    ]));

  Widget riskChart() {
    final counts=<String,int>{'NORMAL':0,'WARNING':0,'HIGH_RISK':0,'UNKNOWN':0};
    for(final item in widget.rows.take(60)){
      final v='${item['risk_level']??'UNKNOWN'}'.toUpperCase();counts[v== 'DANGER'?'HIGH_RISK':counts.containsKey(v)?v:'UNKNOWN'] =
          (counts[v=='DANGER'?'HIGH_RISK':counts.containsKey(v)?v:'UNKNOWN']??0)+1;
    }
    final vals=[counts['NORMAL']!,counts['WARNING']!,counts['HIGH_RISK']!,counts['UNKNOWN']!];
    final colors=[_green,_amber,_red,_muted];
    return surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Risk distribution',style:TextStyle(fontWeight:FontWeight.w800,fontSize:12)),
      const Text('Stored classifications · not current AI forecasts',style:TextStyle(color:_muted,fontSize:10)),
      const SizedBox(height:8),Expanded(child:vals.reduce((a,b)=>a+b)==0?const Center(child:Text('No records')):
        PieChart(PieChartData(centerSpaceRadius:27,sectionsSpace:2,sections:[
          for(int i=0;i<4;i++)if(vals[i]>0)PieChartSectionData(color:colors[i],value:vals[i].toDouble(),title:'${vals[i]}',radius:26,titleStyle:const TextStyle(fontSize:9,fontWeight:FontWeight.bold,color:Colors.white)),
        ]))),
      Row(mainAxisAlignment:MainAxisAlignment.spaceAround,children:[for(int i=0;i<4;i++)Container(width:8,height:8,decoration:BoxDecoration(color:colors[i],shape:BoxShape.circle))]),
    ]));
  }

  Widget aiSummary(Map<String,dynamic> ext) {
    final model=ext['model'] as Map<String,dynamic>?;
    final pred=ext['prediction'] as Map<String,dynamic>?;
    return surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      heading('AI Insights · forecast + explanation',Icons.auto_awesome_outlined,
        hint:'MLR = prediction; Groq = explanatory assessment',trailing:TextButton(onPressed:widget.onOpenAi,child:const Text('Open AI Insights'))),
      const SizedBox(height:9),Wrap(spacing:8,runSpacing:7,children:[
        Chip(label:Text('Groq: ${aiRisk.replaceAll('_',' ')}'),backgroundColor:riskTone(aiRisk).withValues(alpha:.1)),
        Chip(label:Text('MLR: ${model?['active']==true?'TRAINED':'NOT TRAINED'}')),
        Chip(label:Text('10-min prediction: ${pred?['predicted_tilt_deg']==null?'Unavailable':displayValue(pred?['predicted_tilt_deg'],'°')}')),
        Chip(label:Text('Data quality: ${widget.aiAssessment?['data_quality']??'NOT ASSESSED'}')),
      ]),
      const SizedBox(height:6),Text(widget.aiAssessment?['explanation']?.toString() ??
        'No Groq assessment saved. The system will not invent an AI risk score.',
        maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:11)),
      const SizedBox(height:6),Text(model==null?'Train MLR from completed t=0 / t+10 experiments to enable the 10-minute tilt prediction.':
        'Model validation: MAE ${displayValue(model['mae'],'°')}, RMSE ${displayValue(model['rmse'],'°')}; no-change baseline MAE ${displayValue(model['baseline_mae'],'°')}.',
        style:const TextStyle(fontSize:10,color:_muted)),
    ]));
  }
  Widget reportPreview(Map<String,dynamic> ext,List<SlopeIncident> incidents) {
    return surface(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      heading('Report Centre · preview',Icons.description_outlined,
        trailing:TextButton(onPressed:widget.onOpenReports,child:const Text('Generate PDF'))),
      const SizedBox(height:8),
      Container(padding:const EdgeInsets.all(11),decoration:BoxDecoration(color:const Color(0xFFF3EFFB),borderRadius:BorderRadius.circular(11)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('SmartSlope Monitoring Report',style:TextStyle(fontWeight:FontWeight.w900,color:_lavender)),
        const SizedBox(height:4),Text('Device: smartslope-01 · ${widget.rows.length} loaded readings',style:const TextStyle(fontSize:10,color:_muted)),
        Text('Events loaded: ${incidents.length} · Latest reading: ${displayTime(current['created_at'])}',style:const TextStyle(fontSize:10,color:_muted)),
        Text('Device state: $deviceRisk · AI state: $aiRisk',style:TextStyle(fontSize:11,fontWeight:FontWeight.bold,color:riskTone(deviceRisk))),
      ])),
      const SizedBox(height:6),const Text('Reports include timestamps, sensor evidence, model metrics, event history and validation caveats.',style:TextStyle(color:_muted,fontSize:10)),
    ]));
  }

  Widget _operationsBanner(Map<String,dynamic> ext) {
    final cases=ext['cases'] as List<Map<String,dynamic>>? ?? [];
    final open=cases.where((c)=>c['state']=='OPEN').length;
    final overdue=cases.where((c)=>c['state']=='ESCALATED').length;
    final acknowledged=cases.where((c)=>c['state']=='ACKNOWLEDGED').length;
    return surface(padding:const EdgeInsets.symmetric(horizontal:13,vertical:11),child:
      Wrap(spacing:14,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.send_outlined,color:_lavender,size:18),
        Text('Operator workflow · $open open / $acknowledged acknowledged / $overdue escalated',
          style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
        const Text('Notifications: queued/sent status shown per incident in Alerts',
          style:TextStyle(fontSize:11,color:_muted)),
        const Text('Sensor trust: depends on calibration, freshness and missing fields',
          style:TextStyle(fontSize:11,color:_muted)),
      ]));
  }

  @override
  Widget build(BuildContext context){
    final desktop=MediaQuery.sizeOf(context).width>=1080;
    return FutureBuilder<Map<String,dynamic>>(future:extra,builder:(context,snap){
      final ext=snap.data??<String,dynamic>{};
      final events=ext['events'] as List<SlopeIncident>? ?? <SlopeIncident>[];
      final actuator=ext['actuator'] as Map<String,dynamic>?;
      final dt=DateTime.tryParse('${actuator?['recorded_at']??''}');
      final actValid=dt!=null&&DateTime.now().difference(dt).inSeconds<=45;
      final headerInfo='${widget.rows.length} records loaded  ·  ${displayTime(current['created_at'])}';
      return ListView(padding:const EdgeInsets.all(16),children:[Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1700),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('SmartSlope · Operations Center',style:TextStyle(fontWeight:FontWeight.w900,fontSize:23,color:_ink)),
          Text('ESP32-C6 IoT miniature-slope monitoring and early warning prototype',style:TextStyle(color:_muted,fontSize:11)),
        ])),IconButton(onPressed:()=>setState(() { extra = loadExtra(); }),tooltip:'Refresh external records',icon:const Icon(Icons.refresh,color:_lavender))]),
        const SizedBox(height:8),
        if(offline||fault)Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFFFF4E8),borderRadius:BorderRadius.circular(12)),child:Row(children:[
          const Icon(Icons.warning_amber_rounded,color:_amber),const SizedBox(width:8),Expanded(child:Text(offline?
            'OFFLINE · No sensor update in over 45 seconds. Historical values cannot establish current safety.':
            'SENSOR FAULT · Essential measurements are missing. Do not display a safe/normal classification.',
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)))])),
        const SizedBox(height:10),
        WeatherPreWarning(soilPct: SmartSlopeAnalyzer.number(current['soil_pct'])),
        const SizedBox(height:8),
        _operationsBanner(ext),
        const SizedBox(height:10),
        LayoutBuilder(builder:(context,lim){final n=lim.maxWidth>1380?6:lim.maxWidth>750?3:2;final w=(lim.maxWidth-10*(n-1))/n;
          return Wrap(spacing:10,runSpacing:10,children:[
            SizedBox(width:w,child:kpi(Icons.shield_outlined,'Current device state',deviceRisk,detail:offline?'Sensors not reporting':'ESP32 stored category',tone:riskTone(deviceRisk))),
            SizedBox(width:w,child:kpi(Icons.notification_important_outlined,'Recorded alerts','${events.length}',detail:'Latest records loaded',tone:_red)),
            SizedBox(width:w,child:kpi(Icons.sensors,'Sensor inputs','${['soil_pct','rain_pct','vib_last_60s','tilt_deg','temperature','humidity'].where((k)=>current[k]!=null).length} / 6',detail:'Required channels (DHT grouped)',tone:_lavender)),
            SizedBox(width:w,child:kpi(Icons.cloud_outlined,'Local environment',displayValue(current['temperature'],'°C'),detail:'Humidity ${displayValue(current['humidity'],'%')}',tone:const Color(0xFF4D91CB))),
            SizedBox(width:w,child:kpi(Icons.psychology_outlined,'Groq assessment',aiRisk.replaceAll('_',' '),detail:offline?'Unavailable while offline':'Experimental interpretation',tone:riskTone(aiRisk))),
            SizedBox(width:w,child:kpi(Icons.traffic_outlined,'Traffic / barrier',actValid?'${actuator?['traffic_light']??'UNKNOWN'} / ${actuator?['barrier']??'UNKNOWN'}':'NOT REPORTED',detail:actValid?'Recent ESP32 telemetry':'No recent actuator telemetry',tone:actValid?_green:_muted)),
          ]);
        }),const SizedBox(height:12),
        if(desktop)SizedBox(height:510,child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Expanded(flex:6,child:surface(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:heading('3D Engineering Twin',Icons.view_in_ar_outlined,
              hint:'Your latest Three.js model · click points to open real evidence',
              trailing:TextButton(onPressed:widget.onOpenTwin,child:const Text('Full 3D View')))),
            Expanded(child:SlopeTwinView(latest:current,aiAssessment:widget.aiAssessment,history:widget.rows,actuator:actuator,gps:ext['gps'] as Map<String,dynamic>?,prediction:ext['prediction'] as Map<String,dynamic>?,model:ext['model'] as Map<String,dynamic>?,incidents:events,height:435,
              onSelect:(kind,id,type)=>openDetail(kind,id,type,events))),
          ]))),const SizedBox(width:11),Expanded(flex:3,child:monitoring()),const SizedBox(width:11),Expanded(flex:4,child:rightPanels(ext,events)),
        ])) else Column(children:[
          surface(padding:const EdgeInsets.all(9),child:Column(children:[heading('3D Engineering Twin',Icons.view_in_ar_outlined,trailing:TextButton(onPressed:widget.onOpenTwin,child:const Text('Full View'))),
            SlopeTwinView(latest:current,aiAssessment:widget.aiAssessment,history:widget.rows,actuator:actuator,gps:ext['gps'] as Map<String,dynamic>?,prediction:ext['prediction'] as Map<String,dynamic>?,model:ext['model'] as Map<String,dynamic>?,incidents:events,height:390,onSelect:(kind,id,type)=>openDetail(kind,id,type,events))])),
          const SizedBox(height:10),SizedBox(height:480,child:monitoring()),const SizedBox(height:10),SizedBox(height:490,child:rightPanels(ext,events)),
        ]),
        const SizedBox(height:12),LayoutBuilder(builder:(context,lim){final n=lim.maxWidth>1340?5:lim.maxWidth>700?2:1;final w=(lim.maxWidth-10*(n-1))/n;
          return Wrap(spacing:10,runSpacing:10,children:[
            SizedBox(width:w,height:200,child:trendBox('Soil moisture trend','soil_pct',unit:'%')),
            SizedBox(width:w,height:200,child:trendBox('Rain plate trend','rain_pct',tone:const Color(0xFF4F9BDE),unit:'%')),
            SizedBox(width:w,height:200,child:trendBox('Vibration activity','vib_last_60s',tone:_red,unit:'counts / 60 s')),
            SizedBox(width:w,height:200,child:trendBox('Tilt angle','tilt_deg',tone:_lavender,unit:'degrees')),
            SizedBox(width:w,height:200,child:riskChart()),
          ]);
        }),const SizedBox(height:12),
        if(desktop)Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(flex:6,child:aiSummary(ext)),const SizedBox(width:10),Expanded(flex:4,child:reportPreview(ext,events))])
        else Column(children:[aiSummary(ext),const SizedBox(height:10),reportPreview(ext,events)]),
        const SizedBox(height:12),Text('Prototype data only · $headerInfo · AI classification is not certified landslide forecasting. No map or sensor reading is simulated in live mode.',
          style:const TextStyle(color:_muted,fontSize:10)),
      ])))]);
    });
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.rows,required this.keys,required this.colors});
  final List<Map<String,dynamic>> rows;final List<String> keys;final List<Color> colors;
  @override
  Widget build(BuildContext context){
    final chron=rows.take(50).toList().reversed.toList();
    final series=<List<FlSpot>>[];
    for(final key in keys){final points=<FlSpot>[];for(int i=0;i<chron.length;i++){
      final n=SmartSlopeAnalyzer.number(chron[i][key]);if(n!=null&&n.isFinite)points.add(FlSpot(i.toDouble(),n));
    }series.add(points);}
    if(series.every((s)=>s.isEmpty))return const Center(child:Text('No measured data',style:TextStyle(color:_muted,fontSize:11)));
    final all=series.expand((s)=>s).map((s)=>s.y).toList();
    final lower=all.reduce(math.min),upper=all.reduce(math.max),pad=math.max(1.0,(upper-lower).abs()*.15);
    final yMin=math.max(0.0,lower-pad);
    final yMax=math.max(yMin+1,upper+pad);
    return Padding(padding:const EdgeInsets.only(right:9,top:8,bottom:5),child:LineChart(LineChartData(
      minX:0,maxX:math.max(1,chron.length-1).toDouble(),minY:yMin,maxY:yMax,
      lineTouchData:LineTouchData(enabled:true),
      titlesData:FlTitlesData(
        topTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),
        bottomTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),
        rightTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),
        leftTitles:AxisTitles(sideTitles:SideTitles(
          showTitles:true,reservedSize:47,interval:math.max(.25,(yMax-yMin)/4),
          getTitlesWidget:(value,meta)=>Text(
            value.abs()>100?value.toStringAsFixed(0):value.toStringAsFixed(1),
            style:const TextStyle(fontSize:9,color:_muted))))),
      gridData:FlGridData(show:true,horizontalInterval:math.max(.25,(yMax-yMin)/4)),
      borderData:FlBorderData(show:false),
      lineBarsData:[for(int i=0;i<series.length;i++)if(series[i].length>1)LineChartBarData(
        spots:series[i],isCurved:false,barWidth:2.6,color:colors[i%colors.length],dotData:const FlDotData(show:false),
        belowBarData:BarAreaData(show:i==0,color:colors[i%colors.length].withValues(alpha:.08)))],
    )));
  }
}
