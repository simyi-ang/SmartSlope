import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_page.dart';
import 'starter_forecast.dart';

// A 10-minute forecast is shown ONLY when a trained MLR model is registered.
// The button calls a server Edge Function; Groq is NOT the numerical predictor.
class PredictionPanel extends StatefulWidget {
  const PredictionPanel({super.key});
  @override
  State<PredictionPanel> createState()=>_PredictionPanelState();
}
class _PredictionPanelState extends State<PredictionPanel> {
  late Future<Map<String,dynamic>> future;
  bool busy=false;String? message;
  @override
  void initState(){super.initState();future=load();}
  Future<Map<String,dynamic>> load()async {
    final c=Supabase.instance.client;
    Future<List<Map<String,dynamic>>> select(String t,String order,{int limit=30})async{
      try{return List<Map<String,dynamic>>.from(await c.from(t).select().eq('device_id','smartslope-01').order(order,ascending:false).limit(limit));}
      catch(_){return [];}
    }
    final models=await select('mlr_models','trained_at',limit:10);
    final preds=await select('tilt_predictions','issued_at',limit:30);
    final readings=await select('slope_readings','created_at',limit:60);
    return {'models':models,'predictions':preds,'readings':readings};
  }
  Future<void> request()async{
    if(busy)return;setState((){busy=true;message=null;});
    try{
      final result=await Supabase.instance.client.functions.invoke('smartslope-mlr-predict',body:{'device_id':'smartslope-01'});
      if(!mounted)return;
      setState((){message='Prediction function response: ${result.data}';future=load();});
    }catch(e){if(mounted)setState(()=>message='Prediction not generated: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,s){
    final models=s.data?['models'] as List<Map<String,dynamic>>? ?? [];
    final active=models.where((r)=>r['active']==true).toList();
    final model=active.isEmpty?null:active.first;
    final predictions=s.data?['predictions'] as List<Map<String,dynamic>>? ?? [];
    final completed=predictions.where((p)=>p['actual_tilt_deg'] is num).toList();
    final last=predictions.isEmpty?null:predictions.first;
    return DashboardPanel(title:'10-minute Tilt Prediction · Multiple Linear Regression',
      subtitle:'Real trained coefficients, hold-out validation and actual t+10 follow-up — proposal slides 9–10',
      trailing:IconButton(icon:const Icon(Icons.refresh,color:Color(0xFF8068D8)),onPressed:()=>setState(() { future = load(); })),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:6,children:[
          Chip(label:Text(model==null?'MODEL NOT TRAINED':'ACTIVE MLR · ${model['version']}')),
          Chip(label:Text('MAE: ${displayValue(model?['mae'],'°')}')),
          Chip(label:Text('RMSE: ${displayValue(model?['rmse'],'°')}')),
          Chip(label:Text('Baseline MAE: ${displayValue(model?['baseline_mae'],'°')}')),
          Chip(label:Text('Baseline RMSE: ${displayValue(model?['baseline_rmse'],'°')}')),
          Chip(label:Text('Held-out runs: ${model?['validation_samples']??0}')),
        ]),
        const SizedBox(height:12),
        if(model==null)...[
          Builder(builder:(context){
            final readings=s.data?['readings'] as List<Map<String,dynamic>>? ?? [];
            final f=StarterForecast.compute(readings);
            return Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFF3F0FF),borderRadius:BorderRadius.circular(12)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                const Text(StarterForecast.label,style:TextStyle(fontWeight:FontWeight.w800,color:Color(0xFF5B4BD6))),
                const SizedBox(height:6),
                Text(f==null?'No recent tilt reading – starter forecast unavailable.'
                  :'Tilt now: ${f.current.toStringAsFixed(2)}°     Estimated at t+10: ${f.predicted.toStringAsFixed(2)}°',
                  style:const TextStyle(fontWeight:FontWeight.w700)),
                if(f!=null)Text('Trend part: ${f.usedTrend?'${(0.6*f.trendDeg).toStringAsFixed(2)}°':'not enough recent readings'} · Rule drift: ${f.driftDeg.toStringAsFixed(2)}°',
                  style:const TextStyle(fontSize:12,color:Color(0xFF77798D))),
                const SizedBox(height:4),
                const Text(StarterForecast.explanation,style:TextStyle(fontSize:11,color:Color(0xFF77798D))),
              ]));
          }),
          const SizedBox(height:8),
          const Text('No trained MLR model is active yet. Record real 10-minute experiments, train with python/train_mlr.py and activate the model to replace the starter forecast.',
            style:TextStyle(fontSize:12,color:Color(0xFF77798D))),
        ],
        if(model!=null)...[
          // Plain Text (no Row/Expanded): the card sits in a table row sized by intrinsic height.
          if(_earlyWarning(last))Container(
            margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(12),
            decoration:BoxDecoration(color:const Color(0xFFFFF4D6),borderRadius:BorderRadius.circular(12),border:Border.all(color:const Color(0xFFE0A100))),
            child:Text('⚠ EARLY WARNING: tilt is ${displayValue(last?['current_tilt_deg'],'°')} now and the MLR predicts ${displayValue(last?['predicted_tilt_deg'],'°')} by ${displayTime(last?['due_at'])} – at or above the ${_highTiltDeg.toStringAsFixed(0)}° HIGH RISK level. Prepare to close the road and send a team to check the slope.',
              style:const TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF7A4B00)))),
          Text('Current: ${displayValue(last?['current_tilt_deg'],'°')}     Predicted at t+10: ${displayValue(last?['predicted_tilt_deg'],'°')}     Actual at t+10: ${displayValue(last?['actual_tilt_deg'],'°')}',
            style:const TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:6),Text('Most recent forecast issued: ${displayTime(last?['issued_at'])}; due: ${displayTime(last?['due_at'])}. A forecast is not verified until a subsequent real tilt sample is matched.',
            style:const TextStyle(color:Color(0xFF77798D),fontSize:12)),
          const SizedBox(height:12),
          if (completed.length < 2)
            const Text('Two matched predictions are needed to plot forecast and measured tilt.')
          else SizedBox(height:150,child:LineChart(LineChartData(
              titlesData:const FlTitlesData(topTitles:AxisTitles(sideTitles:SideTitles(showTitles:false)),rightTitles:AxisTitles(sideTitles:SideTitles(showTitles:false)),bottomTitles:AxisTitles(sideTitles:SideTitles(showTitles:false))),
              lineBarsData:[
                LineChartBarData(color:const Color(0xFF8068D8),barWidth:2,spots:[for(int i=0;i<completed.length;i++)FlSpot(i.toDouble(),(completed.reversed.toList()[i]['predicted_tilt_deg'] as num).toDouble())]),
                LineChartBarData(color:const Color(0xFF28A68A),barWidth:2,spots:[for(int i=0;i<completed.length;i++)FlSpot(i.toDouble(),(completed.reversed.toList()[i]['actual_tilt_deg'] as num).toDouble())]),
              ],
            ))),
          if (completed.length >= 2) const Row(children:[Icon(Icons.circle,size:11,color:Color(0xFF8068D8)),Text(' Forecast',style:TextStyle(fontSize:11)),SizedBox(width:18),Icon(Icons.circle,size:11,color:Color(0xFF28A68A)),Text(' Actual measured',style:TextStyle(fontSize:11))]),
        ],
        const SizedBox(height:11),Align(alignment:Alignment.centerLeft,child:FilledButton.icon(
          onPressed:busy||model==null?null:request,
          icon:const Icon(Icons.insights_outlined),label:Text(busy?'Requesting...':'Generate verified model forecast'),
        )),
        if(message!=null)Padding(padding:const EdgeInsets.only(top:8),child:SelectableText(message!,style:const TextStyle(fontSize:11))),
        const Padding(padding:EdgeInsets.only(top:7),child:Text('Numerical forecasting requires valid fresh tilt data and the separately deployed MLR Edge Function. These experimental figures are not certified landslide predictions.',
          style:TextStyle(color:Color(0xFF77798D),fontSize:11))),
      ]),
    );
  });
}

/// HIGH RISK tilt (degrees) used by the station rules.
const double _highTiltDeg = 5;

/// Early warning: the newest forecast is still pending (issued within 15 min, not yet matched)
/// and predicts the tilt will reach the HIGH RISK level.
bool _earlyWarning(Map<String,dynamic>? f){
  if(f==null||f['actual_tilt_deg'] is num)return false;
  final p=f['predicted_tilt_deg'], cur=f['current_tilt_deg'];
  final issued=DateTime.tryParse('${f['issued_at']??''}');
  if(p is! num||issued==null||DateTime.now().difference(issued).inMinutes>=15)return false;
  return p.abs()>=_highTiltDeg && !(cur is num && cur.abs()>=_highTiltDeg);
}
