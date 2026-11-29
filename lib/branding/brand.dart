import 'package:flutter/material.dart';
class Brand {
  static const obsidian=Color(0xFF090D16),white=Color(0xFFFFFFFF),cyan=Color(0xFF00A3FF);
}
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key,this.width=116});
  final double width;
  @override Widget build(BuildContext context)=>Semantics(label:'ZASKIA',image:true,
    child:Image.asset('assets/brand/wordmark-${Theme.of(context).brightness==Brightness.dark?'light':'dark'}.png',width:width,fit:BoxFit.contain));
}
class BrandIcon extends StatelessWidget {
  const BrandIcon({super.key,this.size=40});
  final double size;
  @override Widget build(BuildContext context)=>Image.asset('assets/brand/icon.png',width:size,height:size,semanticLabel:'ZASKIA');
}
