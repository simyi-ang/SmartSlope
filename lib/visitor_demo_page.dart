import 'package:flutter/material.dart';
import 'slope_twin_view.dart';
import 'evidence_browser.dart';

// PUBLIC / read-only mode. The DEMO data below are synthetic and NEVER written
// to Supabase. This page never reads private backend tables or camera URLs.
class VisitorDemoPage extends StatelessWidget {
  const VisitorDemoPage({super.key});
  static List<Map<String,dynamic>> sample(){
    final start=DateTime.now().toUtc();
    return [for(int i=0;i<20;i++){
      'id':1000+i,'device_id':'SMARTSLOPE-DEMO',
      'created_at':start.subtract(Duration(seconds:10*i)).toIso8601String(),
      'soil_pct':51.0-i*.3,'rain_pct':45.0-i*.4,'rain_wet':true,
      'vib_last_60s':32+i%4,'tilt_deg':3.4-i*.03,
      'accel_x_g':.05,'accel_y_g':-.01,'accel_z_g':.99,
      'temperature':26.3,'humidity':71.0,'sensor_status':'DEMO',
      'risk_level':'WARNING',
    }];
  }
  @override Widget build(BuildContext context){final rows=sample();
    return Scaffold(appBar:AppBar(title:const Text('SmartSlope · Visitor Demonstration')),
      body:ListView(padding:const EdgeInsets.all(18),children:[
        Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:const Color(0xFFFFF0D5),borderRadius:BorderRadius.circular(12)),
          child:const Row(children:[Icon(Icons.science_outlined),SizedBox(width:9),Expanded(child:Text(
            'VISITOR DEMO — SYNTHETIC EXAMPLE DATA. No physical sensor or camera is connected; no real alerts or risk predictions are shown.',
            style:TextStyle(fontWeight:FontWeight.w700)))])),
        const SizedBox(height:11),
        Card(child:ListTile(leading:const Icon(Icons.directions_car_filled_outlined,color:Color(0xFF6244C4)),
          title:const Text('Commuter mode · Mod pengguna jalan raya · 通勤模式',style:TextStyle(fontWeight:FontWeight.w800)),
          subtitle:const Text('Live CLEAR / CAUTION / CLOSED status for the hillside road in EN / BM / 中文, share to WhatsApp, Waze or Telegram, and report a hazard with a photo.'),
          trailing:const Icon(Icons.open_in_new),
          onTap:()=>openEvidenceUrl(Uri.base.resolve('public_status.html').toString()))),
        const SizedBox(height:11),const Text('Interactive engineering twin',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
        const SizedBox(height:7),const Text('Rotate the miniature landscape, inspect sensors, try the cross-section and replay. Sample readings are illustrative.'),
        const SizedBox(height:12),SlopeTwinView(latest:rows.first,history:rows,height:590,demo:true,
          onSelect:(kind,id,type)=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
            title:Text('Demo selection: $id'),content:const Text('This is a visitor-only synthetic preview. Real sensor readings, incident photos and videos require authorized sign-in.'),
            actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]))),
        const SizedBox(height:10),const Text('No production credentials are exposed in this mode.',style:TextStyle(color:Colors.grey,fontSize:12)),
      ]));
  }
}
