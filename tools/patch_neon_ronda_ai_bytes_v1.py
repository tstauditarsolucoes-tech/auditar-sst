#!/usr/bin/env python3
"""Reuse the original Ronda AI method with selected in-memory photos in QA."""
import re

def adapt_ronda_ai_bytes(source):
    start='  static Future<AiAssistantReply> analyzeSafetyObservationPhoto({'
    end='  static Future<AiAssistantReply> reviewExpressRound('
    if source.count(start)!=1 or source.count(end)!=1:
        raise ValueError('Original Ronda AI method not recognized')
    a=source.index(start); b=source.index(end,a)
    method=source[a:b]
    def one(old,new):
        nonlocal method
        if method.count(old)!=1: raise ValueError('Ronda AI byte adapter anchor: '+old)
        method=method.replace(old,new,1)
    one('    String? secondPhotoPath,',
        '    String? secondPhotoPath,\n    Uint8List? neonPhotoBytes,\n    Uint8List? neonSecondPhotoBytes,')
    one('    if (photoPath.trim().isEmpty) {',
        '''    final useNeonBytes=neonOriginalQa && neonPhotoBytes!=null;
    if (neonOriginalQa && !useNeonBytes && neonSecondPhotoBytes!=null) {
      return const AiAssistantReply(success:false,message:'Selecione a primeira foto.');
    }
    if (!useNeonBytes && photoPath.trim().isEmpty) {''')
    begin='      final file = File(photoPath);'
    finish='      final area = ['
    if method.count(begin)!=1 or method.count(finish)!=1: raise ValueError('Ronda original photo preparation not recognized')
    i=method.index(begin); j=method.index(finish,i)
    old=method[i:j]
    # Original native branch preserved except the declarations lifted so both
    # paths share exactly the same payload, normalization and reply logic.
    for marker in ('final bytes = _prepareRoundPhotoForAi(await file.readAsBytes());','final images = <String>[image];'):
        if old.count(marker)!=1: raise ValueError('Original compaction marker absent')
    old=old.replace('final bytes = _prepareRoundPhotoForAi(await file.readAsBytes());','bytes = _prepareRoundPhotoForAi(await file.readAsBytes());',1)
    old=old.replace('final images = <String>[image];','images.add(image);',1)
    new=r"""      late final Uint8List bytes;
      final images = <String>[];
      if (useNeonBytes) {
        final first=Uint8List.fromList(neonPhotoBytes!);
        final second=neonSecondPhotoBytes==null?null:Uint8List.fromList(neonSecondPhotoBytes);
        if (first.isEmpty || first.length>3145728 ||
            (second!=null && (second.isEmpty || second.length>3145728))) {
          return const AiAssistantReply(success:false,message:'Foto inválida ou acima de 3 MiB.');
        }
        bytes=_prepareRoundPhotoForAi(first);
        images.add('data:image/jpeg;base64,${base64Encode(bytes)}');
        if(second!=null){
          final thumb=_prepareRoundPhotoForAi(second);
          images.add('data:image/jpeg;base64,${base64Encode(thumb)}');
        }
      } else {
""".replace(r'\$', '$')+''.join('  '+line if line.strip() else line for line in old.splitlines(keepends=True))+'      }\n\n'
    method=method[:i]+new+method[j:]
    return source[:a]+method+source[b:]
