import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bubble_ink.dart';
import 'bubble_style.dart';
import 'bubble_tail_painter.dart';
import 'chat_attachment.dart';
import 'chat_capabilities.dart';
import 'chat_channel.dart';
import 'chat_channel_badge.dart';
import 'chat_colors.dart';
import 'chat_reaction.dart';
import 'chat_strings.dart';
import 'chat_theme.dart';
import 'chat_audio.dart';
import 'models.dart';
import 'voice_bubble.dart';

/// Renders a single [ChatMessage] as a chat bubble, honoring the theme's
/// [BubbleStyle], the [ChatCapabilities], and grouping flags.
///
/// Tapping the message text toggles between the original and its
/// [ChatMessage.translation], when one is set.
class MessageBubble extends StatefulWidget {
  /// Creates a message bubble.
  const MessageBubble({
    super.key,
    required this.message,
    this.theme = const ChatTheme.light(),
    this.capabilities = const ChatCapabilities.inApp(),
    this.isFirstInGroup = true,
    this.isLastInGroup = true,
    this.animateIn = false,
    this.onReplyRequested,
    this.onReact,
    this.onOpenAttachment,
    this.onOpenImages,
    this.onCopy,
    this.onRetry,
    this.audioPlayback,
    this.onToggleAudio,
    this.onSeekAudio,
    this.onAudioSpeed,
    this.strings,
    this.textBuilder,
    this.showMeta = true,
  });

  /// The message to render.
  final ChatMessage message;

  /// Visual configuration.
  final ChatTheme theme;

  /// Which affordances are allowed.
  final ChatCapabilities capabilities;

  /// First message of its group; adds top spacing to separate groups.
  final bool isFirstInGroup;

  /// Last message of its group (shows tail + timestamp).
  final bool isLastInGroup;

  /// Whether to run the entrance animation (also gated by motion config).
  final bool animateIn;

  /// Called when the user requests to reply to this message.
  final void Function()? onReplyRequested;

  /// Called with an emoji when the user reacts.
  final void Function(String emoji)? onReact;

  /// Called when the user taps a non-image attachment: a video or a file, with
  /// or without a preview.
  final void Function(ChatAttachment attachment)? onOpenAttachment;

  /// Called when the user taps an image in the album, with the message's full
  /// list of image attachments and the tapped index — so the host can open a
  /// swipeable full-screen gallery.
  final void Function(List<ChatAttachment> images, int index)? onOpenImages;

  /// Called after the message text was copied to the clipboard (e.g. to show
  /// a confirmation). Copy itself is handled internally.
  final VoidCallback? onCopy;

  /// Called when the user taps the retry action on a failed message. Null
  /// hides the action, leaving only the failure reason.
  final VoidCallback? onRetry;

  /// Playback state of whichever voice attachment is currently loaded in the
  /// thread — null when none is.
  final ChatAudioPlayback? audioPlayback;

  /// Called with an audio attachment and its index when its play/pause button
  /// is tapped.
  final void Function(ChatAttachment attachment, int index)? onToggleAudio;

  /// Called with the target position when a voice bubble's bar is dragged.
  final void Function(Duration position)? onSeekAudio;

  /// Called with the next playback rate when the speed chip is tapped.
  final void Function(double speed)? onAudioSpeed;

  /// Overrides the words used by this bubble. Left null, they follow the
  /// ambient locale (see [ChatStrings.of]).
  final ChatStrings? strings;

  /// Renders the message body. Left null, the text is drawn as a plain
  /// `Text`. Supply one to make links tappable or to render rich text; it is
  /// called with the text currently shown (original or translation) and the
  /// style the bubble would have used.
  ///
  /// The returned widget sits inside the tap area that toggles the
  /// translation, so a builder that consumes taps itself takes that
  /// interaction away for the parts it covers.
  final Widget Function(String text, TextStyle style)? textBuilder;

  /// Whether the bubble draws its own meta row (channel badge, time and, for
  /// outgoing messages, the delivery status) in its bottom-right corner.
  ///
  /// Set it to false when the host shows that information elsewhere, e.g. a
  /// line of its own below the bubble: the row is then left out entirely —
  /// no empty line, nothing for screen readers. Defaults to true.
  final bool showMeta;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  /// Shows the translation instead of the original text.
  late bool _showTranslation = _initialSide(widget.message);

  /// Which side the bubble opens on — the translation when it is marked
  /// [ChatTranslation.showFirst], the original otherwise.
  static bool _initialSide(ChatMessage m) => m.translation?.showFirst ?? false;

  @override
  void didUpdateWidget(covariant MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Two reasons to reset which side is shown:
    // 1. A widget of this type can be reused for a different message (e.g. an
    //    unkeyed ListView.builder recycling list items) — a stale toggle must
    //    not leak onto the new message.
    // 2. The host flipped [ChatTranslation.showFirst], e.g. a "show original"
    //    switch above the whole thread. Without this the switch would change
    //    the model and nothing on screen, because the id stayed the same.
    if (oldWidget.message.id != widget.message.id ||
        _initialSide(oldWidget.message) != _initialSide(widget.message)) {
      _showTranslation = _initialSide(widget.message);
    }
  }

  bool get _isOutgoing => widget.message.direction == MessageDirection.outgoing;

  MessageStatus get _effectiveStatus {
    if (!widget.capabilities.readReceipts &&
        widget.message.status == MessageStatus.read) {
      return MessageStatus.delivered;
    }
    return widget.message.status;
  }

  /// The hairline around the bubble, when the host set one for this
  /// direction. Null leaves the bubble borderless as before.
  Border? _border(ChatColors colors) {
    final farbe = _isOutgoing
        ? colors.outgoingBubbleBorder
        : colors.incomingBubbleBorder;
    return farbe == null ? null : Border.all(color: farbe);
  }

  /// The message body, drawn by the host's [MessageBubble.textBuilder] when
  /// it supplied one and as a plain `Text` otherwise.
  Widget _body(ChatTheme theme, Color textColor) {
    final style = theme.typography.body.copyWith(color: textColor);
    final builder = widget.textBuilder;
    return builder == null
        ? Text(_displayText, style: style)
        : builder(_displayText, style);
  }

  /// The text currently shown: the translation while toggled on, the
  /// original otherwise.
  String get _displayText {
    final t = widget.message.translation;
    if (t != null && _showTranslation) return t.text;
    return widget.message.text;
  }

  /// Opens a context menu anchored at the long-press position (not a bottom
  /// sheet), like a native message dropdown. [strings] is the already
  /// resolved [ChatStrings] from [build] — resolved once there, passed down
  /// rather than looked up again.
  Future<void> _openActions(
    BuildContext context,
    Offset globalPosition,
    ChatStrings strings,
  ) async {
    if (widget.theme.motion.hapticsEnabled &&
        widget.theme.motion.hapticOnLongPress) {
      HapticFeedback.mediumImpact();
    }
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    );
    final menuColor = widget.theme.colors.incomingText;
    final selected = await showMenu<String>(
      context: context,
      position: position,
      color: widget.theme.colors.composer,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        if (widget.capabilities.reactions)
          PopupMenuItem<String>(
            enabled: false,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: ['👍', '❤️', '😂', '😮', '😢']
                  .map(
                    (e) => IconButton(
                      icon: Text(e, style: const TextStyle(fontSize: 22)),
                      onPressed: () {
                        Navigator.of(context).pop();
                        if (widget.theme.motion.hapticsEnabled &&
                            widget.theme.motion.hapticOnReaction) {
                          HapticFeedback.selectionClick();
                        }
                        widget.onReact?.call(e);
                      },
                    ),
                  )
                  .toList(),
            ),
          ),
        // Antworten anbieten nur, wenn der Gastgeber es auch entgegennimmt --
        // ein Menuepunkt ohne Rueckruf tut nichts.
        if (widget.capabilities.replies && widget.onReplyRequested != null)
          PopupMenuItem<String>(
            value: 'reply',
            child: _menuRow(widget.theme.icons.reply, strings.reply, menuColor),
          ),
        if (widget.message.text.isNotEmpty)
          PopupMenuItem<String>(
            value: 'copy',
            child: _menuRow(widget.theme.icons.copy, strings.copy, menuColor),
          ),
      ],
    );
    if (selected == 'reply') {
      widget.onReplyRequested?.call();
    } else if (selected == 'copy') {
      Clipboard.setData(ClipboardData(text: widget.message.text));
      widget.onCopy?.call();
    }
  }

  Widget _menuRow(IconData icon, String label, Color color) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final message = widget.message;
    final capabilities = widget.capabilities;
    final strings = ChatStrings.of(context, override: widget.strings);
    final colors = theme.colors;
    final bubbleColor = _isOutgoing
        ? colors.outgoingBubble
        : colors.incomingBubble;
    final textColor = _isOutgoing ? colors.outgoingText : colors.incomingText;
    final ink = colors.inkFor(bubbleColor, isOutgoing: _isOutgoing);

    // Angehängte Bilder werden IMMER gezeigt. Dass eine Nachricht welche hat,
    // beweist, dass der Kanal sie befördert hat -- `capabilities.media` regelt
    // nur, ob man selbst welche anhängen darf (siehe Composer).
    final albumAttachments = _nonAudio(message.attachments);
    final hasMedia = albumAttachments.isNotEmpty;
    final maxBubbleWidth = MediaQuery.of(context).size.width * 0.75;

    Widget bubble = Container(
      // Bei Fotos ein sehr knapper Rahmen -- das Bild soll die Bubble fast füllen.
      padding: hasMedia
          ? const EdgeInsets.all(3)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      decoration: BoxDecoration(
        color: bubbleColor,
        borderRadius: _borderRadius(),
        border: _border(colors),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message.replyTo != null && capabilities.replies)
            Padding(
              padding: hasMedia
                  ? const EdgeInsets.fromLTRB(8, 6, 8, 0)
                  : EdgeInsets.zero,
              child: _ReplyQuote(
                refText: message.replyTo!,
                theme: theme,
                ink: ink,
              ),
            ),
          // Audio-Anhaenge bekommen eine eigene Blase; das Album weiter unten
          // sieht sie nicht mehr, sonst landeten sie als Datei-Zeile darin.
          for (final entry in _audioEntries(message.attachments))
            VoiceBubble(
              attachment: entry.value,
              messageId: message.id,
              attachmentIndex: entry.key,
              theme: theme,
              ink: ink.text,
              playback: widget.audioPlayback,
              onToggle: widget.onToggleAudio == null
                  ? null
                  : () => widget.onToggleAudio!(entry.value, entry.key),
              onSeek: widget.onSeekAudio,
              onSpeed: widget.onAudioSpeed,
              strings: strings,
            ),
          if (hasMedia)
            ClipRRect(
              borderRadius: BorderRadius.circular(
                (theme.bubbleRadius - 3).clamp(0, theme.bubbleRadius),
              ),
              child: _Album(
                attachments: albumAttachments,
                onOpen: widget.onOpenAttachment,
                onOpenImages: widget.onOpenImages,
                theme: theme,
                strings: strings,
              ),
            ),
          if ((message.headline ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                message.headline!,
                style: theme.typography.body.copyWith(
                  color: textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (message.transcriptState == ChatTranscriptState.pending ||
              message.transcriptState == ChatTranscriptState.unavailable)
            Padding(
              padding: hasMedia
                  ? const EdgeInsets.fromLTRB(8, 6, 8, 0)
                  : EdgeInsets.zero,
              child: Text(
                message.transcriptState == ChatTranscriptState.pending
                    ? strings.transcribing
                    : strings.transcriptUnavailable,
                style: theme.typography.body.copyWith(
                  color: ink.muted,
                  fontStyle:
                      message.transcriptState == ChatTranscriptState.pending
                      ? FontStyle.italic
                      : null,
                ),
              ),
            ),
          if (message.transcriptState == ChatTranscriptState.done &&
              message.text.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(hasMedia ? 8 : 0, 6, 8, 0),
              child: Text(
                strings.transcriptLabel,
                style: theme.typography.timestamp.copyWith(color: ink.muted),
              ),
            ),
          if (message.text.isNotEmpty &&
              message.transcriptState != ChatTranscriptState.pending &&
              message.transcriptState != ChatTranscriptState.unavailable)
            Padding(
              padding: hasMedia
                  ? const EdgeInsets.fromLTRB(8, 6, 8, 0)
                  : EdgeInsets.zero,
              child: message.translation == null
                  ? _body(theme, textColor)
                  : GestureDetector(
                      onTap: () =>
                          setState(() => _showTranslation = !_showTranslation),
                      child: _body(theme, textColor),
                    ),
            ),
          // Ohne Zeitzeile: Text unter einem Foto braucht etwas Luft nach
          // unten, sonst klebt er am Rand.
          if (!widget.showMeta && hasMedia && message.text.isNotEmpty)
            const SizedBox(height: 6),
          // Zeit und Häkchen sitzen rechts unten in der Blase — die Zeile
          // selbst ist schmal, deshalb muss sie ausgerichtet werden.
          if (widget.showMeta)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: hasMedia
                    ? const EdgeInsets.fromLTRB(8, 3, 6, 3)
                    : const EdgeInsets.only(top: 4),
                child: _MetaRow(
                  time: _formatTime(message.at),
                  isOutgoing: _isOutgoing,
                  showStatus: _isOutgoing,
                  status: _effectiveStatus,
                  theme: theme,
                  ink: ink,
                  bubbleColor: bubbleColor,
                  channel: message.channel,
                ),
              ),
            ),
          // The translated-language / strings.original label only makes
          // sense next to the text it toggles — hidden along with it when
          // there is no text to show (e.g. a media-only message).
          if (message.translation != null && message.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _showTranslation
                    ? message.translation!.languageLabel
                    : strings.original,
                style: theme.typography.timestamp.copyWith(color: ink.muted),
              ),
            ),
        ],
      ),
    );

    final showTail = theme.showBubbleTail && widget.isLastInGroup;
    if (showTail) {
      bubble = Stack(
        clipBehavior: Clip.none,
        children: [
          bubble,
          Positioned(
            bottom: 0,
            left: _isOutgoing ? null : -6,
            right: _isOutgoing ? -6 : null,
            child: CustomPaint(
              size: const Size(10, 12),
              painter: BubbleTailPainter(
                color: bubbleColor,
                isOutgoing: _isOutgoing,
              ),
            ),
          ),
        ],
      );
    }

    Widget content = Column(
      crossAxisAlignment: _isOutgoing
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        bubble,
        // Rendered below the bubble, not inside it: the bubble's fill color
        // is themed for the message text, not for an error color — placing
        // it inside risked low-contrast text (e.g. red error on a blue
        // outgoing bubble).
        if ((message.errorText ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 14,
                  color: theme.colors.errorOnBackground,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    message.errorText!,
                    // Truncated rather than wrapped without limit: an
                    // unbreakable long word (or just a long reason on a
                    // narrow screen) must not be able to force this row
                    // wider than the retry action below, which needs to
                    // keep its own size regardless of how long the reason
                    // gets.
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.timestamp.copyWith(
                      fontSize: (theme.typography.timestamp.fontSize ?? 11) + 1,
                      color: theme.colors.errorOnBackground,
                    ),
                  ),
                ),
                if (widget.onRetry != null) ...[
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: widget.onRetry,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      // Kept visually as a plain text link (no chip, no
                      // border), but the tappable box itself is floored to
                      // the commonly recommended 44x44 minimum touch target.
                      // shrinkWrap avoids adding Material's own 48dp platform
                      // margin on top of that floor.
                      minimumSize: const Size(44, 44),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      strings.retry,
                      style: theme.typography.timestamp.copyWith(
                        fontSize:
                            (theme.typography.timestamp.fontSize ?? 11) + 1,
                        color: theme.colors.errorOnBackground,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (capabilities.reactions && message.reactions.isNotEmpty)
          _Reactions(reactions: message.reactions, theme: theme),
      ],
    );

    final canReply = capabilities.replies && widget.onReplyRequested != null;
    final canAct =
        capabilities.reactions || canReply || message.text.isNotEmpty;
    content = GestureDetector(
      onLongPressStart: canAct
          ? (details) => _openActions(context, details.globalPosition, strings)
          : null,
      onHorizontalDragEnd: canReply
          ? (details) {
              final v = details.primaryVelocity ?? 0;
              if ((_isOutgoing && v < -200) || (!_isOutgoing && v > 200)) {
                widget.onReplyRequested?.call();
              }
            }
          : null,
      child: content,
    );

    final aligned = Align(
      alignment: _isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(
          left: 12,
          right: 12,
          top: widget.isFirstInGroup ? 6 : 2,
          bottom: 2,
        ),
        child: content,
      ),
    );

    if (widget.animateIn && theme.motion.bubbleEntrance) {
      return _EntranceAnimation(
        duration: theme.motion.bubbleEntranceDuration,
        curve: theme.motion.entranceCurve,
        isOutgoing: _isOutgoing,
        child: aligned,
      );
    }
    return aligned;
  }

  BorderRadius _borderRadius() {
    final theme = widget.theme;
    final r = theme.bubbleRadius;
    if (theme.bubbleStyle == BubbleStyle.minimal) {
      return BorderRadius.circular(r);
    }
    const small = Radius.circular(5);
    final big = Radius.circular(r);
    // Tighten the corner nearest the tail when it is the last in the group --
    // but only when a tail is actually painted there (see showBubbleTail):
    // with no tail, tightening the corner would leave a stray asymmetric
    // corner with nothing to justify it.
    final tightenCorner = theme.showBubbleTail && widget.isLastInGroup;
    if (_isOutgoing) {
      return BorderRadius.only(
        topLeft: big,
        topRight: big,
        bottomLeft: big,
        bottomRight: tightenCorner ? small : big,
      );
    }
    return BorderRadius.only(
      topLeft: big,
      topRight: big,
      bottomLeft: tightenCorner ? small : big,
      bottomRight: big,
    );
  }
}

class _EntranceAnimation extends StatefulWidget {
  const _EntranceAnimation({
    required this.child,
    required this.duration,
    required this.curve,
    required this.isOutgoing,
  });

  final Widget child;
  final Duration duration;
  final Curve curve;
  final bool isOutgoing;

  @override
  State<_EntranceAnimation> createState() => _EntranceAnimationState();
}

class _EntranceAnimationState extends State<_EntranceAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: widget.duration)..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _c, curve: widget.curve);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(widget.isOutgoing ? 0.15 : -0.15, 0.1),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({
    required this.refText,
    required this.theme,
    required this.ink,
  });

  final ChatMessageRef refText;
  final ChatTheme theme;

  /// Colors of the bubble this quote is drawn on -- not derived from
  /// [theme.colors] directly, so the quote stays legible regardless of which
  /// bubble (incoming/outgoing, or a custom host color) it lands on.
  final BubbleInk ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: ink.line, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (refText.senderLabel != null)
            Text(
              refText.senderLabel!,
              style: theme.typography.senderName.copyWith(color: ink.text),
            ),
          Text(
            refText.snippet,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.replyQuote.copyWith(color: ink.muted),
          ),
        ],
      ),
    );
  }
}

/// Renders a message's attachments as a WhatsApp-style album: a single large
/// image, or a 2-column grid for multiple, with a "+N" overlay past four.
/// Videos and files with a preview image follow as a tile of their own, all
/// other attachments as a file row.
class _Album extends StatelessWidget {
  const _Album({
    required this.attachments,
    required this.onOpen,
    required this.onOpenImages,
    required this.theme,
    required this.strings,
  });

  final List<ChatAttachment> attachments;
  final void Function(ChatAttachment)? onOpen;
  final void Function(List<ChatAttachment> images, int index)? onOpenImages;
  final ChatTheme theme;

  /// Resolved by the caller's [ChatStrings.of] — not looked up again here.
  final ChatStrings strings;

  static const double _gap = 2;

  ImageProvider? _providerFor(ChatAttachment a) =>
      a.thumbnail ??
      (a.thumbnailUrl != null
          ? theme.imageProvider(a.thumbnailUrl!)
          : (a.url != null ? theme.imageProvider(a.url!) : null));

  @override
  Widget build(BuildContext context) {
    final images = attachments
        .where((a) => a.kind == AttachmentKind.image && _providerFor(a) != null)
        .toList();

    final others = attachments.where((a) => !images.contains(a)).toList();
    if (others.isEmpty) return _images(images);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (images.isNotEmpty) _images(images),
        for (final (i, a) in others.indexed)
          if (_previewFor(a) case final preview?)
            Padding(
              padding: EdgeInsets.only(top: images.isEmpty && i == 0 ? 0 : _gap),
              child: a.kind == AttachmentKind.video
                  ? _video(a, preview)
                  : _document(a, preview),
            )
          else
            _fileRow(a),
      ],
    );
  }

  /// Vorschaubild eines Videos oder einer Datei. Anders als bei Bildern zählt
  /// [ChatAttachment.url] nicht: sie zeigt auf die Datei selbst.
  ImageProvider? _previewFor(ChatAttachment a) => switch (a.kind) {
        AttachmentKind.video || AttachmentKind.file => a.thumbnail ??
            (a.thumbnailUrl == null
                ? null
                : theme.imageProvider(a.thumbnailUrl!)),
        _ => null,
      };

  Widget _fileRow(ChatAttachment a) => Padding(
        padding: const EdgeInsets.all(6),
        child: GestureDetector(
          onTap: onOpen == null ? null : () => onOpen!(a),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_outlined, size: 20),
              const SizedBox(width: 6),
              Flexible(child: Text(a.fileName ?? strings.file)),
            ],
          ),
        ),
      );

  /// Hülle einer Vorschau: ein Knopf mit dem Namen der Datei.
  Widget _previewButton(ChatAttachment a, Widget child) => Semantics(
        // Eigener Knoten: sonst geht der Knopf in der ganzen Blase auf.
        container: true,
        button: true,
        label: a.fileName ?? strings.file,
        excludeSemantics: true,
        onTap: onOpen == null ? null : () => onOpen!(a),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen == null ? null : () => onOpen!(a),
          child: child,
        ),
      );

  /// Standbild mit Abspiel-Zeichen; Name (oder Format und Größe) klein unten.
  Widget _video(ChatAttachment a, ImageProvider preview) => _previewButton(
        a,
        AspectRatio(
          aspectRatio: 1.6,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ..._picture(preview, broken: true),
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 40,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (a.fileName != null)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    margin: const EdgeInsets.all(6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      a.fileName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.timestamp
                          .copyWith(color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  /// Oberer Teil der ersten Seite, darunter die gewohnte Datei-Zeile. Die Seite
  /// füllt die Breite; abgeschnitten wird nur unten.
  Widget _document(ChatAttachment a, ImageProvider preview) => _previewButton(
        a,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1.6,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                // Eine weiße Seite in einer weißen Blase braucht eine Kante.
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: theme.colors.incomingText.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: _picture(
                    preview,
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topCenter,
                    broken: true,
                  ),
                ),
              ),
            ),
            _fileRow(a),
          ],
        ),
      );

  Widget _images(List<ChatAttachment> images) {
    void open(int index) => onOpenImages?.call(images, index);

    // Ein Bild: breit über die Bubble, leicht liegendes Format.
    if (images.length == 1) {
      return AspectRatio(
        aspectRatio: 1.6,
        child: _tile(images.first, onTap: () => open(0)),
      );
    }

    // Mehrere: 2-Spalten-Grid quadratischer Kacheln (Expanded -> passt sich der
    // echten Bubble-Breite an, kein Overflow); ab dem 5. Bild "+N" auf der 4.
    final show = images.length > 4 ? 4 : images.length;
    final plusMore = images.length > 4 ? images.length - 4 : 0;
    final rows = <Widget>[];
    for (var i = 0; i < show; i += 2) {
      final hasRight = i + 1 < show;
      final li = i;
      final ri = i + 1;
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
          child: hasRight
              ? Row(
                  children: [
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: _tile(images[li], onTap: () => open(li)),
                      ),
                    ),
                    const SizedBox(width: _gap),
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: 1,
                        // "+N" liegt auf dem 4. sichtbaren Bild (Index 3).
                        child: _tile(
                          images[ri],
                          onTap: () => open(ri),
                          plusMore: ri == 3 ? plusMore : 0,
                        ),
                      ),
                    ),
                  ],
                )
              // Ungerade Anzahl: letztes Bild über die volle Breite (liegend).
              : AspectRatio(
                  aspectRatio: 2,
                  child: _tile(images[li], onTap: () => open(li)),
                ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _tile(ChatAttachment a, {VoidCallback? onTap, int plusMore = 0}) {
    final provider = _providerFor(a)!;
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ..._picture(provider),
          if (plusMore > 0)
            Container(
              color: Colors.black54,
              alignment: Alignment.center,
              child: Text(
                '+$plusMore',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Platzhalterfläche und das Bild darüber: so steht die Bubble sofort und das
  /// Bild blendet sauber ein, statt „leer -> plopp". Mit [broken] bleibt bei
  /// einem unlesbaren Bild nur die Fläche.
  List<Widget> _picture(
    ImageProvider provider, {
    BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center,
    bool broken = false,
  }) =>
      [
        Container(color: theme.colors.incomingBubble),
        Image(
          image: provider,
          fit: fit,
          alignment: alignment,
          errorBuilder: broken ? (_, _, _) => const SizedBox.shrink() : null,
          frameBuilder: (context, child, frame, wasSyncLoaded) {
            if (wasSyncLoaded) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: child,
            );
          },
        ),
      ];
}

class _Reactions extends StatelessWidget {
  const _Reactions({required this.reactions, required this.theme});

  final List<MessageReaction> reactions;
  final ChatTheme theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 4,
        children: reactions.map((r) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: theme.colors.reactionChipBackground,
              borderRadius: BorderRadius.circular(12),
              border: r.reactedByMe
                  ? Border.all(color: theme.colors.accent, width: 1)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r.emoji,
                  style: theme.typography.reaction.copyWith(
                    color: theme.colors.reactionChipText,
                  ),
                ),
                if (r.count > 1) ...[
                  const SizedBox(width: 2),
                  Text(
                    '${r.count}',
                    style: theme.typography.reaction.copyWith(
                      color: theme.colors.reactionChipText,
                    ),
                  ),
                ],
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.time,
    required this.isOutgoing,
    required this.showStatus,
    required this.status,
    required this.theme,
    required this.ink,
    required this.bubbleColor,
    this.channel,
  });

  final String time;
  final bool isOutgoing;
  final bool showStatus;
  final MessageStatus status;
  final ChatTheme theme;

  /// Colors of the bubble this row sits inside.
  final BubbleInk ink;

  /// Fill color of the bubble this row sits inside, needed to keep the read
  /// receipt tick's own hue readable via [readableOn].
  final Color bubbleColor;

  /// The channel this message travelled over, if known — shown as a compact
  /// badge before the timestamp.
  final ChatChannel? channel;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (channel != null)
          ChatChannelBadge(
            channel: channel!,
            compact: true,
            theme: theme,
            surface: bubbleColor,
          ),
        Text(
          time,
          style: theme.typography.timestamp.copyWith(color: ink.muted),
        ),
        if (showStatus) ...[
          const SizedBox(width: 4),
          _StatusIcon(
            status: status,
            ink: ink,
            bubbleColor: bubbleColor,
            theme: theme,
          ),
        ],
      ],
    );
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({
    required this.status,
    required this.ink,
    required this.bubbleColor,
    required this.theme,
  });

  final MessageStatus status;
  final BubbleInk ink;
  final Color bubbleColor;
  final ChatTheme theme;

  @override
  Widget build(BuildContext context) {
    final icons = theme.icons;
    switch (status) {
      case MessageStatus.sending:
        return Icon(Icons.access_time, size: 12, color: ink.muted);
      case MessageStatus.sent:
        return Icon(icons.sent, size: 14, color: ink.muted);
      case MessageStatus.delivered:
        return Icon(icons.delivered, size: 14, color: ink.muted);
      case MessageStatus.read:
        return Icon(
          icons.read,
          size: 14,
          color: readableOn(bubbleColor, theme.colors.readReceipt, target: 3.0),
        );
      case MessageStatus.failed:
        return Icon(
          icons.error,
          size: 14,
          color: readableOn(bubbleColor, theme.colors.error, target: 3.0),
        );
    }
  }
}

String _formatTime(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Audio-Anhaenge mit ihrem Index in der Original-Liste -- der Index
/// unterscheidet zwei Sprachnachrichten in derselben Nachricht.
Iterable<MapEntry<int, ChatAttachment>> _audioEntries(
  List<ChatAttachment> attachments,
) sync* {
  for (var i = 0; i < attachments.length; i++) {
    if (attachments[i].kind == AttachmentKind.audio) {
      yield MapEntry(i, attachments[i]);
    }
  }
}

/// Alles ausser Audio -- das Album stellt Bilder und Dateien dar.
List<ChatAttachment> _nonAudio(List<ChatAttachment> attachments) =>
    attachments.where((a) => a.kind != AttachmentKind.audio).toList();
