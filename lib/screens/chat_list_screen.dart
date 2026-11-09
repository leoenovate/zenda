import 'dart:async';
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/message.dart';
import '../services/firebase_service.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import 'chat_screen.dart';
import '../widgets/theme/theme_switcher.dart';

class ChatListScreen extends StatefulWidget {
  final List<Student> students;
  final MessageSender userType;
  final String userName;
  final bool embedded;

  const ChatListScreen({
    super.key,
    required this.students,
    required this.userType,
    required this.userName,
    this.embedded = false,
  });

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Student> filteredStudents = [];
  Map<String, int> unreadMessages = {};
  StreamSubscription<Map<String, int>>? _unreadSub;

  @override
  void initState() {
    super.initState();
    filteredStudents = List.from(widget.students);
    _searchController.addListener(_filterStudents);

    _unreadSub = FirebaseService.getAllUnreadMessages(widget.userType).listen((counts) {
      if (!mounted) return;
      setState(() {
        unreadMessages = counts;
      });
    });
  }

  @override
  void dispose() {
    _unreadSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _filterStudents() {
    setState(() {
      final query = _searchController.text.toLowerCase();
      if (query.isEmpty) {
        filteredStudents = List.from(widget.students);
      } else {
        filteredStudents = widget.students
            .where((student) =>
                student.name.toLowerCase().contains(query) ||
                (student.registrationNumber?.toLowerCase().contains(query) ?? false) ||
                (student.fatherName?.toLowerCase().contains(query) ?? false) ||
                (student.motherName?.toLowerCase().contains(query) ?? false))
            .toList();
      }
    });
  }

  void _openChat(Student student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          student: student,
          userType: widget.userType,
          userName: widget.userName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Messages'),
        actions: [
          const ThemeSwitcher(),
          IconButton(
            icon: const Icon(Icons.help_outline),
            onPressed: () => _showHelpDialog(context),
            tooltip: 'Help',
          ),
        ],
      ),
      body: body,
    );
  }

  int get _totalUnread =>
      unreadMessages.entries
          .where((e) => widget.students.any((s) => s.id == e.key))
          .fold(0, (sum, e) => sum + e.value);

  Widget _buildHeaderBlock(BuildContext context) {
    final unread = _totalUnread;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ZPageHeader(title: 'Messages'),
        if (unread > 0) ...[
          const SizedBox(height: 4),
          Text(
            '$unread unread',
            style: AppTheme.mono(fontSize: 12.5, color: zMeta(context)),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _searchController,
          decoration: const InputDecoration(
            hintText: 'Search',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    final compact = zIsCompact(context);
    final pad = compact ? 16.0 : 24.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth > 900 + pad * 2
            ? (constraints.maxWidth - 900) / 2
            : pad;
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(side, compact ? 14 : 20, side, 20),
          itemCount: 1 + (filteredStudents.isEmpty ? 1 : filteredStudents.length),
          itemBuilder: (context, index) {
            if (index == 0) return _buildHeaderBlock(context);
            if (filteredStudents.isEmpty) {
              return ZEmpty(
                icon: Icons.search_off_rounded,
                title: 'No ${T.v.l(T.v.members)} found',
                action: _searchController.text.isEmpty
                    ? null
                    : OutlinedButton(
                        onPressed: _searchController.clear,
                        child: const Text('Clear search'),
                      ),
              );
            }

            final student = filteredStudents[index - 1];
            final unreadCount = unreadMessages[student.id] ?? 0;

            return Padding(
              key: ValueKey(student.id),
              padding: const EdgeInsets.only(bottom: 8),
              child: _ConversationTile(
                student: student,
                unreadCount: unreadCount,
                onTap: () => _openChat(student),
              ),
            );
          },
        );
      },
    );
  }

  void _showHelpDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Help'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHelpItem(
                  context,
                  Icons.search_rounded,
                  'Search',
                  'By name or ID.',
                ),
                _buildHelpItem(
                  context,
                  Icons.mark_chat_unread_outlined,
                  'Unread',
                  'Orange badge = unread count.',
                ),
                _buildHelpItem(
                  context,
                  Icons.chat_bubble_outline_rounded,
                  'Chat',
                  'Tap a ${T.v.l(T.v.member)} to open.',
                ),
              ],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildHelpItem(
    BuildContext context,
    IconData icon,
    String title,
    String description,
  ) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ZIconBox(icon, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: s.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TextStyle(color: s.onSurfaceVariant, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  final Student student;
  final int unreadCount;
  final VoidCallback onTap;

  const _ConversationTile({
    required this.student,
    required this.unreadCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final contact = student.fatherName ?? student.motherName;
    final shifts = student.sessionIds.length;
    final label = contact ??
        (shifts == 0
            ? 'No ${T.v.l(T.v.shift)}'
            : '$shifts ${T.v.l(shifts == 1 ? T.v.shift : T.v.shifts)}');
    final reg = (student.registrationNumber ?? '').trim();
    final meta = zMeta(context);

    return ZCard(
      padding: EdgeInsets.zero,
      radius: 12,
      onTap: onTap,
      child: ZListRow(
        leading: ZAvatar(student.name, size: 36),
        title: student.name,
        // One meta line: contact (or shifts) · ID (mono).
        subtitleWidget: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: label),
              if (reg.isNotEmpty) ...[
                const TextSpan(text: ' · '),
                TextSpan(text: reg, style: AppTheme.mono(fontSize: 12, color: meta)),
              ],
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: meta),
        ),
        trailing: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: unreadCount > 0
              // Orange = attention: unread messages.
              ? Container(
                  constraints: const BoxConstraints(minWidth: 26),
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: s.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    unreadCount > 99 ? '99+' : '$unreadCount',
                    style: AppTheme.mono(fontSize: 12, color: s.onPrimary)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                )
              : Icon(Icons.chevron_right_rounded, color: meta),
        ),
      ),
    );
  }
}
