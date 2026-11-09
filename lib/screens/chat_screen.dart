import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../widgets/z_loading.dart';
import '../models/student.dart';
import '../models/message.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../widgets/chat/message_bubble.dart';
import '../widgets/chat/message_input.dart';
import '../widgets/theme/theme_switcher.dart';
import 'package:intl/intl.dart';
import '../utils/responsive_builder.dart';

class ChatScreen extends StatefulWidget {
  final Student student;
  final MessageSender userType;
  final String userName;

  const ChatScreen({
    super.key,
    required this.student,
    required this.userType,
    required this.userName,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ScrollController _scrollController = ScrollController();
  Stream<List<Message>>? _messagesStream;
  bool _isFirstLoad = true;
  
  @override
  void initState() {
    super.initState();
    _messagesStream = FirebaseService.getMessagesStream(widget.student.id!);
    
    // Mark messages as read when chat is opened
    _messagesStream?.listen((messages) {
      for (final message in messages) {
        if (!message.isRead && message.sender != widget.userType) {
          FirebaseService.markMessageAsRead(message.id);
        }
      }
      
      // Scroll to bottom on first load
      if (_isFirstLoad && messages.isNotEmpty) {
        _isFirstLoad = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }


  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final appBarFg =
        Theme.of(context).appBarTheme.foregroundColor ?? s.onSurface;
    final sessions = widget.student.sessionIds;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              // Uniform grey avatar, shell tone on the basalt bar.
              decoration: const BoxDecoration(
                color: AppColors.shell2,
                shape: BoxShape.circle,
              ),
              child: Text(
                ZAvatar.initials(widget.student.name),
                style: const TextStyle(
                  color: AppColors.cream,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.student.name,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    sessions.isEmpty
                        ? 'No ${T.v.l(T.v.shift)}'
                        : '${sessions.length} ${T.v.l(sessions.length == 1 ? T.v.shift : T.v.shifts)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: appBarFg.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          const ThemeSwitcher(),
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () {
              _showStudentInfo(context);
            },
            tooltip: '${T.v.member} info',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<Message>>(
                    stream: _messagesStream,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                        return const ZLoading();
                      }

                      if (snapshot.hasError) {
                        return Center(
                          child: SingleChildScrollView(
                            padding: context.screenPadding,
                            // ZEmpty hides `message`, so the failure reason
                            // goes in `action` to stay visible.
                            child: ZEmpty(
                              icon: Icons.error_outline_rounded,
                              title: 'Couldn\'t load messages',
                              action: Text(
                                '${snapshot.error}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        );
                      }

                      final messages = snapshot.data ?? [];
                      if (messages.isEmpty) {
                        return Center(
                          child: SingleChildScrollView(
                            padding: context.screenPadding,
                            child: const ZEmpty(
                              icon: Icons.chat_bubble_outline_rounded,
                              title: 'No messages yet',
                              message: 'Start the conversation!',
                            ),
                          ),
                        );
                      }

                      // Group messages by date
                      final Map<String, List<Message>> messagesByDate = {};
                      for (final message in messages) {
                        final dateStr = _getDateString(message.timestamp);
                        if (!messagesByDate.containsKey(dateStr)) {
                          messagesByDate[dateStr] = [];
                        }
                        messagesByDate[dateStr]!.add(message);
                      }

                      return ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: EdgeInsets.symmetric(
                          vertical: context.spacingMd,
                          horizontal: context.isMobile ? 4 : context.spacingSm,
                        ),
                        itemCount: messagesByDate.keys.length,
                        itemBuilder: (context, dateIndex) {
                          final date = messagesByDate.keys.elementAt(dateIndex);
                          final dateMessages = messagesByDate[date]!;

                          return Column(
                            children: [
                              _buildDateDivider(date),
                              ...dateMessages.map((message) {
                                return MessageBubble(
                                  key: ValueKey(message.id),
                                  message: message,
                                  isCurrentUser: message.sender == widget.userType,
                                );
                              }),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
                MessageInput(
                  studentId: widget.student.id!,
                  sender: widget.userType,
                  senderName: widget.userName,
                  onMessageSent: _scrollToBottom,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateDivider(String date) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: s.outlineVariant)),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: s.surfaceContainer,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              date,
              style: TextStyle(
                color: zMeta(context),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: Divider(color: s.outlineVariant)),
        ],
      ),
    );
  }

  String _getDateString(DateTime date) {
    final now = DateTime.now();
    if (date.year == now.year && date.month == now.month && date.day == now.day) {
      return 'Today';
    }

    final yesterday = now.subtract(const Duration(days: 1));
    if (date.year == yesterday.year && date.month == yesterday.month && date.day == yesterday.day) {
      return 'Yesterday';
    }

    if (now.difference(date).inDays < 7) {
      return DateFormat('EEEE').format(date); // Weekday name
    }

    return DateFormat('MMMM d, yyyy').format(date);
  }

  void _showStudentInfo(BuildContext context) {
    final student = widget.student;
    // fatherName/motherName are the stored fields; they are shown as two
    // neutral emergency contacts.
    final c = T.v.contact;
    final items = <(String, String, bool)>[
      ('ID', student.registrationNumber ?? 'N/A', true),
      ('Gender', student.gender == 'M' ? 'Male' : 'Female', false),
      (T.v.shifts, student.sessionIds.isEmpty ? 'None' : '${student.sessionIds.length}', false),
      ('$c 1', student.fatherName ?? 'N/A', false),
      ('Phone', student.fatherPhone ?? 'N/A', true),
      ('$c 2', student.motherName ?? 'N/A', false),
      ('Phone', student.motherPhone ?? 'N/A', true),
    ];
    // AlertDialog measures intrinsic width, so size the grid explicitly
    // (no LayoutBuilder) — two columns when there is room, one on phones.
    final maxW = math.max(
      200.0,
      math.min(460.0, MediaQuery.sizeOf(context).width - 112),
    );
    final colW = maxW >= 360 ? (maxW - 16) / 2 : maxW;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            ZAvatar(student.name, size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                student.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: SizedBox(
            width: maxW,
            child: Wrap(
              spacing: 16,
              runSpacing: 14,
              children: [
                for (final (label, value, mono) in items)
                  SizedBox(
                    width: colW,
                    child: _buildInfoItem(label, value, mono: mono),
                  ),
              ],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(String label, String value, {bool mono = false}) {
    final s = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w500,
            color: zMeta(context),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: mono && value != 'N/A'
              ? AppTheme.mono(fontSize: 14, color: s.onSurface)
              : TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: s.onSurface),
        ),
      ],
    );
  }
}
