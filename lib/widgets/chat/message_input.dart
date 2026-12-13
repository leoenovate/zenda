import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/firebase_service.dart';
import '../../models/message.dart';
import '../../theme/app_colors.dart';
import '../../utils/responsive_builder.dart';

class MessageInput extends StatefulWidget {
  final String studentId;
  final MessageSender sender;
  final String senderName;
  final Function()? onMessageSent;

  const MessageInput({
    super.key,
    required this.studentId,
    required this.sender,
    required this.senderName,
    this.onMessageSent,
  });

  @override
  State<MessageInput> createState() => _MessageInputState();
}

class _MessageInputState extends State<MessageInput> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _imagePicker = ImagePicker();
  bool _isLoading = false;
  bool _isUploadingAttachment = false;
  String? _attachmentPath;
  String? _attachmentUrl;
  Uint8List? _attachmentBytes;
  
  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (_focusNode.hasFocus) {
        // Add a small delay to ensure the keyboard is fully visible
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            widget.onMessageSent?.call();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    if (_isUploadingAttachment) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Still uploading…')),
      );
      return;
    }
    final message = _controller.text.trim();
    if (message.isEmpty && _attachmentUrl == null) return;
    
    setState(() {
      _isLoading = true;
    });
    
    try {
      await FirebaseService.sendMessage(
        studentId: widget.studentId,
        content: message,
        sender: widget.sender,
        senderName: widget.senderName,
        attachmentUrl: _attachmentUrl,
      );
      if (!mounted) return;

      _controller.clear();
      setState(() {
        _attachmentPath = null;
        _attachmentUrl = null;
        _attachmentBytes = null;
      });
      
      if (widget.onMessageSent != null) {
        widget.onMessageSent!();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Not sent: $e'),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _pickImage() async {
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (picked == null) return;

      setState(() {
        _isUploadingAttachment = true;
        _attachmentPath = picked.name;
        _attachmentUrl = null;
      });

      Uint8List bytes;
      if (kIsWeb) {
        bytes = await picked.readAsBytes();
      } else {
        bytes = await File(picked.path).readAsBytes();
      }

      final ext = picked.name.contains('.')
          ? picked.name.substring(picked.name.lastIndexOf('.') + 1).toLowerCase()
          : 'jpg';
      final storagePath =
          'chat_attachments/${widget.studentId}/${DateTime.now().millisecondsSinceEpoch}.$ext';

      final ref = FirebaseStorage.instance.ref(storagePath);
      final metadata = SettableMetadata(
        contentType: 'image/${ext == 'jpg' ? 'jpeg' : ext}',
      );
      await ref.putData(bytes, metadata);
      final url = await ref.getDownloadURL();

      if (!mounted) return;
      setState(() {
        _attachmentBytes = bytes;
        _attachmentUrl = url;
        _isUploadingAttachment = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploadingAttachment = false;
        _attachmentPath = null;
        _attachmentUrl = null;
        _attachmentBytes = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Attach failed: $e'),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
        ),
      );
    }
  }

  void _removeAttachment() {
    setState(() {
      _attachmentPath = null;
      _attachmentUrl = null;
      _attachmentBytes = null;
    });
  }


  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final bool isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Container(
      padding: EdgeInsets.fromLTRB(
        context.isMobile ? 10 : 16,
        8,
        context.isMobile ? 10 : 16,
        context.isMobile ? 8 : 12,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: s.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Attachment preview
          if (_attachmentPath != null) ...[
            Stack(
              children: [
                Container(
                  height: context.isMobile ? 84 : 104,
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: s.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: s.outlineVariant),
                    image: _attachmentBytes != null
                        ? DecorationImage(
                            image: MemoryImage(_attachmentBytes!),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: _attachmentBytes == null
                      ? Center(
                          child: Icon(
                            Icons.image_outlined,
                            size: context.isMobile ? 30 : 36,
                            color: s.onSurfaceVariant,
                          ),
                        )
                      : null,
                ),
                if (_isUploadingAttachment)
                  Positioned.fill(
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: s.secondary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(s.onSecondary),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Material(
                    color: s.secondary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _isUploadingAttachment ? null : _removeAttachment,
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          Icons.close_rounded,
                          color: s.onSecondary,
                          size: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],

          // Pill input bar: [attach] [ message field ] [orange send]
          LayoutBuilder(
            builder: (context, constraints) {
              final pill = BorderRadius.circular(26);

              final attachButton = IconButton(
                icon: const Icon(Icons.attach_file_rounded, size: 21),
                onPressed: _isLoading ? null : _pickImage,
                color: s.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
                tooltip: 'Attach file',
              );

              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Text field
                  Expanded(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: isLandscape ? 100 : 130,
                      ),
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        decoration: InputDecoration(
                          hintText: 'Message…',
                          filled: true,
                          fillColor: s.surface,
                          border: OutlineInputBorder(
                            borderRadius: pill,
                            borderSide: BorderSide(color: s.outlineVariant),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: pill,
                            borderSide: BorderSide(color: s.outlineVariant),
                          ),
                          disabledBorder: OutlineInputBorder(
                            borderRadius: pill,
                            borderSide: BorderSide(color: s.outlineVariant),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: pill,
                            borderSide: BorderSide(color: s.onSurface, width: 1.4),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          prefixIcon: Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: attachButton,
                          ),
                        ),
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 1,
                        maxLines: isLandscape ? 3 : 5,
                        enabled: !_isLoading,
                        style: TextStyle(fontSize: context.isMobile ? 14.5 : 15.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Send button (the one orange action)
                  IconButton.filled(
                    icon: _isLoading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(s.onPrimary),
                            ),
                          )
                        : const Icon(Icons.arrow_upward_rounded, size: 22),
                    onPressed: _isLoading ? null : _sendMessage,
                    style: IconButton.styleFrom(
                      backgroundColor: s.primary,
                      foregroundColor: s.onPrimary,
                      disabledBackgroundColor: s.primary.withValues(alpha: 0.55),
                      disabledForegroundColor: s.onPrimary,
                      fixedSize: const Size(44, 44),
                      minimumSize: const Size(44, 44),
                    ),
                    tooltip: 'Send message',
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
