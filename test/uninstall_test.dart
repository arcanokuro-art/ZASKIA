import 'package:path/path.dart' as paths;
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/uninstall/uninstall_service.dart';

void main(){
  test('erase removes private data and managed models, preserves shared originals and symlink targets',()async{
    final temp=await Directory.systemTemp.createTemp('zaskia-uninstall-test-');
    final root=Directory(await temp.resolveSymbolicLinks());
    try{
      final support=await Directory('${root.path}/private').create();
      final cache=await Directory('${root.path}/cache').create();
      final shared=await Directory('${root.path}/shared').create();
      final original=await File('${shared.path}/original.gguf').writeAsString('keep');
      final backup=await File('${shared.path}/ZASKIA-123456.zaskia').writeAsString('delete');
      final temporary=await Directory('${shared.path}/.zaskia-backup-safe123').create();
      await File('${temporary.path}/archive').writeAsString('partial backup');
      final personal=await Directory('${shared.path}/.zaskia-backup-personal').create();
      final note=await File('${personal.path}/notes.txt').writeAsString('keep');
      final revision=await Directory('${shared.path}/Qwen--Qwen/${'a'*40}').create(recursive:true);
      await File('${revision.path}/model.gguf.part').writeAsString('delete');
      final imported=await Directory('${shared.path}/imports/model-Abc123').create(recursive:true);
      await File('${imported.path}/copy.gguf').writeAsString('delete');
      await File('${support.path}/chats.json').writeAsString('delete');
      await File('${cache.path}/cache.bin').writeAsString('delete');
      await Link('${support.path}/outside').create(shared.path);
      final plan=await UninstallPlan.discover(privateRoots:[support.path,cache.path],modelRoots:[shared.path],backupRoots:[shared.path]);
      expect(plan.paths.map(paths.normalize),containsAll([support.path,cache.path,revision.path,imported.path].map(paths.normalize)));
      expect(plan.paths.map(paths.normalize), isNot(contains(paths.normalize(shared.path))));
      await plan.erase();
      expect(await backup.exists(),false);
      expect(await temporary.exists(),false);
      expect(await note.readAsString(),'keep');
      expect(await support.exists(),false);
      expect(await cache.exists(),false);
      expect(await revision.exists(),false);
      expect(await imported.exists(),false);
      expect(await original.readAsString(),'keep');
      await plan.erase(); // Retrying after partial success is safe.
    }finally{await root.delete(recursive:true);}
  });
  test('rejects filesystem root and refuses deletion through a replaced ancestor',()async{
    await expectLater(UninstallPlan.discover(privateRoots:['/'],modelRoots:[],backupRoots:[]),throwsStateError);
    final root=await Directory.systemTemp.createTemp('zaskia-uninstall-link-');
    try{
      final parent=await Directory('${root.path}/parent').create();
      final target=await Directory('${parent.path}/app').create();
      final outside=await Directory('${root.path}/outside').create();
      final keep=await File('${outside.path}/app/keep').create(recursive:true);
      final plan=await UninstallPlan.discover(privateRoots:[target.path],modelRoots:[],backupRoots:[]);
      await parent.delete(recursive:true);
      await Link(parent.path).create(outside.path);
      await expectLater(plan.erase(),throwsStateError);
      expect(await keep.exists(),true);
    }finally{await root.delete(recursive:true);}
  });
}
