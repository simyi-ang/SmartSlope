// Flutter Web-only GPS map. Displays a map only with an actual Supabase GPS fix.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

class GpsMapView extends StatefulWidget {
  const GpsMapView({super.key,this.gps});
  final Map<String,dynamic>? gps;
  @override
  State<GpsMapView> createState()=>_GpsMapViewState();
}
class _GpsMapViewState extends State<GpsMapView> {
  late final String type;
  late final html.IFrameElement frame;
  bool get hasFix=>widget.gps?['fix']==true &&
    widget.gps?['latitude'] is num && widget.gps?['longitude'] is num &&
    (widget.gps!['latitude'] as num).toDouble().abs()<=90 &&
    (widget.gps!['longitude'] as num).toDouble().abs()<=180;
  @override
  void initState(){super.initState();type='smart-slope-gps-${identityHashCode(this)}';
    frame=html.IFrameElement()..src='gps_map.html'..title='SmartSlope device GPS map';
    frame.style..width='100%'..height='100%'..border='0';
    frame.onLoad.listen((_){send();});
    ui_web.platformViewRegistry.registerViewFactory(type,(int id)=>frame);
  }
  @override
  void didUpdateWidget(covariant GpsMapView old){super.didUpdateWidget(old);send();}
  void send(){if(!hasFix)return;
    frame.contentWindow?.postMessage({'type':'smartslope-gps',
      'lat':widget.gps!['latitude'],'lng':widget.gps!['longitude'],
      'device_id':widget.gps!['device_id']??'smartslope-01'},Uri.base.origin);
  }
  @override
  Widget build(BuildContext context)=> ClipRRect(borderRadius:BorderRadius.circular(11),child:
    !hasFix?Container(color:const Color(0xFFF3F0FA),alignment:Alignment.center,child:const Column(mainAxisSize:MainAxisSize.min,children:[
      Icon(Icons.location_off_outlined,color:Color(0xFF938AA7),size:35),SizedBox(height:8),
      Text('GPS fix unavailable',style:TextStyle(color:Color(0xFF6E7080),fontWeight:FontWeight.w700)),
      Text('No location is guessed.',style:TextStyle(fontSize:10,color:Color(0xFF8C8C98)))
    ])):HtmlElementView(viewType:type));
}
