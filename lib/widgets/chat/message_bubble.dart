import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/message.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../utils/responsive_builder.dart';

/// Chat bubble. Own messages: basalt bubble with light text. Others: white bubble
/// with a hairline border and a small initials avatar.
class MessageBubble extends StatelessWidget {
  final Message message;
  final bool isCurrentUser;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isCurrentUser,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final messageTime = DateFormat.Hm().format(message.timestamp);
    final bubbleColor = isCurrentUser ? s.secondary : s.surface;
    final textColor = isCurrentUser ? s.onSecondary : s.onSurface;
    final metaColor = textColor.withValues(alpha: 0.6);

    // Adjust bubble width based on screen size
    final screenWidth = MediaQuery.of(context).size.width;
    final maxBubbleWidth = context.isMobile
        ? screenWidth * 0.75
        : context.isTablet
            ? screenWidth * 0.6
            : screenWidth * 0.45;

    final senderLabel = message.senderName?.isNotEmpty == true
        ? message.senderName!
        : (message.sender == MessageSender.school ? T.v.org : T.v.contact);

    final hasAttachment =
        message.attachmentUrl != null && message.attachmentUrl!.isNotEmpty;
    final imgW = context.isMobile ? 180.0 : 220.0;
    final imgH = context.isMobile ? 130.0 : 160.0;

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: 3,
        horizontal: context.spacingSm,
      ),
      child: Row(
        mainAxisAlignment:
            isCurrentUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isCurrentUser) ...[
            ZAvatar(senderLabel, size: 28),
            const SizedBox(width: 8),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            child: Container(
              padding: EdgeInsets.fromLTRB(
                hasAttachment ? 6 : 14,
                hasAttachment ? 6 : 10,
                hasAttachment ? 6 : 14,
                8,
              ),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isCurrentUser ? 18 : 6),
                  bottomRight: Radius.circular(isCurrentUser ? 6 : 18),
                ),
                border: isCurrentUser
                    ? null
                    : Border.all(color: s.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Attachment image if present
                  if (hasAttachment) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Image.network(
                        message.attachmentUrl!,
                        fit: BoxFit.cover,
                        width: imgW,
                        height: imgH,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return Container(
                            width: imgW,
                            height: imgH,
                            color: s.surfaceContainer,
                            alignment: Alignment.center,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: loadingProgress.expectedTotalBytes != null
                                  ? loadingProgress.cumulativeBytesLoaded /
                                      loadingProgress.expectedTotalBytes!
                                  : null,
                            ),
                          );
                        },
                        errorBuilder: (context, _, __) => Container(
                          width: imgW,
                          height: imgH * 0.66,
                          color: s.surfaceContainer,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: s.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],

                  // Message text
                  if (message.content.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: hasAttachment ? 8 : 0,
                      ),
                      child: Text(
                        message.content,
                        style: TextStyle(
                          color: textColor,
                          fontSize: context.isMobile ? 14.5 : 15,
                          height: 1.4,
                        ),
                      ),
                    ),

                  // Message timestamp
                  Padding(
                    padding: EdgeInsets.only(
                      top: 4,
                      left: hasAttachment ? 8 : 0,
                      right: hasAttachment ? 8 : 0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          messageTime,
                          style: AppTheme.mono(fontSize: 11, color: metaColor),
                        ),
                        if (isCurrentUser) ...[
                          const SizedBox(width: 4),
                          // Read = full-strength tick, sent = muted (no
                          // orange: orange is for actions and attention).
                          Icon(
                            message.isRead ? Icons.done_all : Icons.done,
                            size: 14,
                            color: message.isRead ? textColor : metaColor,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
