import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreiseck_chat/kreiseck_chat.dart';

// 1x1 transparentes PNG als gültige Bytes für MemoryImage im Test.
final _pixel = MemoryImage(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));

final _video = ChatAttachment(
  kind: AttachmentKind.video,
  thumbnail: _pixel,
  url: 'https://beispiel.invalid/clip.mp4',
  fileName: 'Video · MP4 · 2,6 MB',
);
final _dokument = ChatAttachment(
  kind: AttachmentKind.file,
  thumbnail: _pixel,
  fileName: 'angebot.pdf',
);
final _bild = ChatAttachment(kind: AttachmentKind.image, thumbnail: _pixel);

void main() {
  late List<ChatAttachment> geoeffnet;
  late List<(List<ChatAttachment>, int)> bilder;

  setUp(() {
    geoeffnet = [];
    bilder = [];
  });

  Future<void> zeige(WidgetTester tester, List<ChatAttachment> anhaenge) =>
      tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MessageBubble(
              message: ChatMessage(
                id: 't',
                direction: MessageDirection.incoming,
                text: '',
                at: DateTime(2026, 7, 21, 14, 32),
                attachments: anhaenge,
              ),
              capabilities: const ChatCapabilities.inApp(),
              onOpenAttachment: geoeffnet.add,
              onOpenImages: (b, i) => bilder.add((b, i)),
            ),
          ),
        ),
      ));

  testWidgets('video with a preview: tile with play symbol, tap opens the file',
      (tester) async {
    await zeige(tester, [_video]);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.text('Video · MP4 · 2,6 MB'), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file_outlined), findsNothing);

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(geoeffnet, [_video]);
    expect(bilder, isEmpty, reason: 'ein Video gehört nie in den Bildbetrachter');
  });

  testWidgets('document with a preview: top of the page above the name',
      (tester) async {
    await zeige(tester, [_dokument]);
    final bild = tester.widget<Image>(find.byType(Image));
    expect(bild.fit, BoxFit.fitWidth);
    expect(bild.alignment, Alignment.topCenter);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(
      tester.getTopLeft(find.text('angebot.pdf')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(Image)).dy),
    );

    await tester.tap(find.byType(Image));
    await tester.tap(find.text('angebot.pdf'));
    expect(geoeffnet, [_dokument, _dokument]);
    expect(bilder, isEmpty);
  });

  testWidgets('without a preview nothing changes: a plain file row, the url is no preview',
      (tester) async {
    const ohne = [
      ChatAttachment(
        kind: AttachmentKind.video,
        url: 'https://beispiel.invalid/clip.mp4',
        fileName: 'clip.mp4',
      ),
      ChatAttachment(kind: AttachmentKind.file, fileName: 'liste.zip'),
    ];
    await zeige(tester, ohne);
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.byIcon(Icons.insert_drive_file_outlined), findsNWidgets(2));
    await tester.tap(find.text('clip.mp4'));
    expect(geoeffnet, [ohne.first]);
  });

  testWidgets('mixed: photos stay an album, video, document and plain file follow',
      (tester) async {
    const zip = ChatAttachment(kind: AttachmentKind.file, fileName: 'liste.zip');
    await zeige(tester, [_video, _bild, zip, _dokument, _bild]);
    expect(find.byType(Image), findsNWidgets(4));
    expect(find.text('liste.zip'), findsOneWidget);

    await tester.tap(find.byType(Image).first);
    expect(bilder, hasLength(1));
    expect(bilder.single.$1, [_bild, _bild], reason: 'nur Fotos im Betrachter');
    expect(geoeffnet, isEmpty);
    await tester.ensureVisible(find.text('liste.zip'));
    await tester.tap(find.text('liste.zip'));
    expect(geoeffnet, [zip]);
  });

  testWidgets('a broken preview leaves the tile usable', (tester) async {
    final kaputt = ChatAttachment(
      kind: AttachmentKind.video,
      thumbnail: MemoryImage(base64Decode('AAAA')),
      fileName: 'clip.mp4',
    );
    await tester.runAsync(() async {
      await zeige(tester, [kaputt]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(geoeffnet, [kaputt]);
  });

  testWidgets('screen reader: one button with the name', (tester) async {
    final griff = tester.ensureSemantics();
    await zeige(tester, [_video]);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Video · MP4 · 2,6 MB')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    griff.dispose();
  });
}
