import 'package:flutter/material.dart';

class Brand {
  static const obsidian=Color(0xFF090D16),white=Color(0xFFFFFFFF),cyan=Color(0xFF00A3FF);
}

/// Official supplied wordmark; no font file or generated lettering is used.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key,this.width=116});
  final double width;
  @override Widget build(BuildContext context) {
    final dark=Theme.of(context).brightness==Brightness.dark;
    return Semantics(label:'ZASKIA',image:true,child:Container(
      width:width,
      padding:dark?const EdgeInsets.symmetric(horizontal:6,vertical:3):EdgeInsets.zero,
      decoration:BoxDecoration(color:dark?Brand.white:null,borderRadius:BorderRadius.circular(5)),
      child:Image.asset('assets/brand/wordmark.webp',fit:BoxFit.contain),
    ));
  }
}

/// In-app avatar, deliberately distinct from the operating-system launcher.
class BrandIcon extends StatelessWidget {
  const BrandIcon({super.key,this.size=40});
  final double size;
  @override Widget build(BuildContext context)=>Image.asset(
    'assets/brand/avatar.webp',width:size,height:size,fit:BoxFit.contain,semanticLabel:'ZASKIA');
}
