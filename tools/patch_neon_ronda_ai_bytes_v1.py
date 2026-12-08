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
    modern='await _preparePhotoForAiAsync(' in old
    if modern:
        # v3.29.145 / v3.30.64 and later: preserve the exact adaptive
        # compression parameters for both native and memory-based photos.
        first_pattern=r'final bytes\s*=\s*await _preparePhotoForAiAsync\(\s*await file\.readAsBytes\(\),\s*maxDimension:\s*720,\s*quality:\s*55,\s*maxBytes:\s*650000,\s*\);'
        first=re.search(first_pattern,old)
        if not first: raise ValueError('Original async compression changed')
        first_call=first.group().replace('final bytes','bytes',1).replace('await file.readAsBytes()','first',1)
        old,n=re.subn(first_pattern,lambda m:m.group().replace('final bytes','bytes',1),old)
        if n!=1: raise ValueError('Ambiguous async compression')
        image_pattern=r"final images = <String>\[\s*('data:image/jpeg;base64,\$\{base64Encode\(bytes\)\}',)\s*\];"
        old,n=re.subn(image_pattern,lambda m:'images.add('+m.group(1)[:-1]+');',old)
        if n!=1: raise ValueError('Original async image list changed')
        second_pattern=r'final thumb\s*=\s*await _preparePhotoForAiAsync\(\s*await second\.readAsBytes\(\),\s*maxDimension:\s*560,\s*quality:\s*48,\s*maxBytes:\s*420000,\s*\);'
        second=re.search(second_pattern,old)
        if not second: raise ValueError('Original second async compression changed')
        second_call=second.group().replace('await second.readAsBytes()','second',1)
    else:
        for marker in ('final bytes = _prepareRoundPhotoForAi(await file.readAsBytes());','final images = <String>[image];'):
            if old.count(marker)!=1: raise ValueError('Original compaction marker absent')
        old=old.replace('final bytes = _prepareRoundPhotoForAi(await file.readAsBytes());','bytes = _prepareRoundPhotoForAi(await file.readAsBytes());',1)
        old=old.replace('final images = <String>[image];','images.add(image);',1)
        first_call='bytes=_prepareRoundPhotoForAi(first);'
        second_call='final thumb=_prepareRoundPhotoForAi(second);'
    new=r"""      late final Uint8List bytes;
      final images = <String>[];
      if (useNeonBytes) {
        final first=Uint8List.fromList(neonPhotoBytes!);
        final second=neonSecondPhotoBytes==null?null:Uint8List.fromList(neonSecondPhotoBytes);
        if (first.isEmpty || first.length>3145728 ||
            (second!=null && (second.isEmpty || second.length>3145728))) {
          return const AiAssistantReply(success:false,message:'Foto inválida ou acima de 3 MiB.');
        }
        __FIRST_COMPRESSION__
        images.add('data:image/jpeg;base64,${base64Encode(bytes)}');
        if(second!=null){
          __SECOND_COMPRESSION__
          images.add('data:image/jpeg;base64,${base64Encode(thumb)}');
        }
      } else {
""".replace(r'\$', '$').replace('__FIRST_COMPRESSION__',first_call).replace('__SECOND_COMPRESSION__',second_call)+''.join('  '+line if line.strip() else line for line in old.splitlines(keepends=True))+'      }\n\n'
    method=method[:i]+new+method[j:]
    return source[:a]+method+source[b:]

def adapt_photo_isolate(source):
    # Flutter Web has no native isolates. Preserve the same image routine,
    # using Future.sync only in the opted-in browser build.
    marker='    return Isolate.run(\n      () => _preparePhotoForAi('
    if source.count(marker)!=1: raise ValueError('Original async image helper absent')
    return "import 'package:flutter/foundation.dart' as neonFoundation;\n"+source.replace(marker,'''    if (neonOriginalQa && neonFoundation.kIsWeb) {
      return Future<Uint8List>.sync(() => _preparePhotoForAi(
        originalBytes, maxDimension:maxDimension, quality:quality, maxBytes:maxBytes));
    }
'''+marker,1)
