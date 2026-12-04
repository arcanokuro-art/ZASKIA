import 'package:flutter/material.dart';

/// Labels participate in normal layout, including at large text scales.
class FormLabel extends StatelessWidget {
  const FormLabel({super.key,required this.label,required this.child});
  final String label;
  final Widget child;
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.symmetric(vertical:12),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(label,style:Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height:10),child,
    ]),
  );
}
