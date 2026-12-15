import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class QuickReactionSendButton extends StatefulWidget {
  final TextEditingController controller;
  final String quickReaction;
  final VoidCallback onSendText;
  final ValueChanged onSendQuickReaction;
  final ValueChanged? onChangeQuickReaction;
  final Color sendButtonColor;

  const QuickReactionSendButton({
    super.key,
    required this.controller,
    required this.quickReaction,
    required this.onSendText,
    required this.onSendQuickReaction,
    this.onChangeQuickReaction,
    this.sendButtonColor = const Color(0xFF0084FF),
  });

  @override
  State createState() => _QuickReactionSendButtonState();
}

class _QuickReactionSendButtonState extends State<QuickReactionSendButton> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.trim().isNotEmpty;
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant QuickReactionSendButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      _hasText = widget.controller.text.trim().isNotEmpty;
      widget.controller.addListener(_onTextChanged);
    }
  }

  void _onTextChanged() {
    final next = widget.controller.text.trim().isNotEmpty;
    if (next != _hasText && mounted) {
      setState(() => _hasText = next);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _openReactionPicker() {
    if (widget.onChangeQuickReaction == null) return;
    HapticFeedback.mediumImpact();
    showQuickReactionPicker(
      context: context,
      currentEmoji: widget.quickReaction,
      onSelected: widget.onChangeQuickReaction!,
    );
  }

  @override
  Widget build(BuildContext context) {
    final emoji = widget.quickReaction.trim().isNotEmpty ? widget.quickReaction : '👍';

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 170),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
      child: _hasText
          ? IconButton(
              key: const ValueKey('send_btn'),
              tooltip: 'Send',
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
              icon: Icon(Icons.send_rounded, color: widget.sendButtonColor, size: 26),
              onPressed: () {
                HapticFeedback.lightImpact();
                widget.onSendText();
              },
            )
          : GestureDetector(
              key: ValueKey('reaction_$emoji'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onSendQuickReaction(emoji);
              },
              onLongPress: _openReactionPicker,
              child: Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                child: Text(
                  emoji,
                  style: const TextStyle(fontSize: 26, height: 1.1),
                ),
              ),
            ),
    );
  }
}

/// কীবোর্ডের সব ইমোজি ও ক্যাটাগরি পিকার ওপেন করার ফাংশন
Future showQuickReactionPicker({
  required BuildContext context,
  required String currentEmoji,
  required ValueChanged onSelected,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14191F),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _FullEmojiReactionPickerSheet(
      currentEmoji: currentEmoji,
      onSelected: onSelected,
    ),
  );
}

class _FullEmojiReactionPickerSheet extends StatefulWidget {
  final String currentEmoji;
  final ValueChanged onSelected;

  const _FullEmojiReactionPickerSheet({
    required this.currentEmoji,
    required this.onSelected,
  });

  @override
  State createState() => _FullEmojiReactionPickerSheetState();
}

class _FullEmojiReactionPickerSheetState extends State<_FullEmojiReactionPickerSheet> {
  final TextEditingController _keyboardCtrl = TextEditingController();
  final FocusNode _keyboardFocus = FocusNode();
  int _selectedCategory = 0;
  bool _pickingDone = false;

  static final List _recentEmojis = [
    '👍', '❤️', '🥰', '😂', '😭', '😍', '🔥', '👏', '🎉', '💯', '🙏', '😘',
    '🥺', '🤣', '😅', '💕', '💖', '✨', '😮', '😢', '😡', '🤝', '😎', '🥳',
  ];

  static const List _categories = [
    {
      'icon': '🔥',
      'label': 'জনপ্রিয়',
      'emojis': [],
    },
    {
      'icon': '😀',
      'label': 'স্মাইলি',
      'emojis': [
        '😀', '😃', '😄', '😁', '😆', '😅', '🤣', '😂', '🙂', '🙃', '😉', '😊',
        '😇', '🥰', '😍', '🤩', '😘', '😗', '☺️', '😚', '😙', '🥲', '😋', '😛',
        '😜', '🤪', '😝', '🤑', '🤗', '🤭', '🤫', '🤔', '🤐', '🤨', '😐', '😑',
        '😶', '😏', '😒', '🙄', '😬', '😮‍💨', '🤥', '😌', '😔', '😪', '🤤', '😴',
        '😷', '🤒', '🤕', '🤢', '🤮', '🤧', '🥵', '🥶', '🥴', '😵', '🤯', '🤠',
        '🥳', '🥸', '😎', '🤓', '🧐', '😕', '😟', '🙁', '☹️', '😮', '😯', '😲',
        '😳', '🥺', '😦', '😧', '😨', '😰', '😥', '😢', '😭', '😱', '😖', '😣',
        '😞', '😓', '😩', '😫', '🥱', '😤', '😡', '😠', '🤬', '😈', '👿', '💀',
        '☠️', '💩', '🤡', '👹', '👺', '👻', '👽', '👾', '🤖', '😺', '😸', '😹',
        '😻', '😼', '😽', '🙀', '😿', '😾',
      ],
    },
    {
      'icon': '❤️',
      'label': 'ভালোবাসা',
      'emojis': [
        '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❤️‍🔥', '❤️‍🩹',
        '❣️', '💕', '💞', '💓', '💗', '💖', '💘', '💝', '💟', '💌', '💋', '🫶',
        '💑', '👩‍❤️‍👨', '👨‍❤️‍👨', '👩‍❤️‍👩', '💏', '💍', '💎', '💐', '🌹', '🥀', '🌺', '🌸',
        '🌼', '🌻', '🌷', '🪷', '🍫', '🧸', '🎀', '🎁',
      ],
    },
    {
      'icon': '👍',
      'label': 'হাত ও মানুষ',
      'emojis': [
        '👍', '👎', '👊', '✊', '🤛', '🤜', '👏', '🙌', '👐', '🤲', '🤝', '🙏',
        '👋', '🤚', '🖐️', '✋', '🖖', '👌', '🤌', '🤏', '✌️', '🤞', '🤟', '🤘',
        '🤙', '👈', '👉', '👆', '🖕', '👇', '☝️', '🫵', '✍️', '💅', '🤳', '💪',
        '🦾', '🦵', '🦶', '👂', '👃', '🧠', '🫀', '👀', '👁️', '👅', '👄', '🫦',
        '👶', '🧒', '👦', '👧', '🧑', '👨', '👩', '🧓', '👴', '👵', '👮', '🕵️',
        '💂', '🥷', '👷', '🤴', '👸', '👳', '👲', '🧕', '🤵', '👰', '🤰', '🤱',
        '👼', '🎅', '🤶', '🦸', '🦹', '🧙', '🧚', '🧛', '🧜', '🧝', '🧞', '🧟',
        '💃', '🕺', '👯', '🧘', '🏃', '🚶',
      ],
    },
    {
      'icon': '🐼',
      'label': 'প্রাণী ও খাবার',
      'emojis': [
        '🐶', '🐱', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼', '🐻‍❄️', '🐨', '🐯', '🦁',
        '🐮', '🐷', '🐸', '🐵', '🙈', '🙉', '🙊', '🐔', '🐧', '🐦', '🐤', '🦆',
        '🦅', '🦉', '🦇', '🐺', '🐗', '🐴', '🦄', '🐝', '🐛', '🦋', '🐌', '🐞',
        '🐢', '🐍', '🦎', '🦖', '🦕', '🐙', '🦑', '🦐', '🦀', '🐡', '🐠', '🐟',
        '🐬', '🐳', '🦈', '🐊', '🐅', '🐆', '🦓', '🦍', '🐘', '🦛', '🦏', '🐪',
        '🦒', '🦘', '🐃', '🐄', '🐎', '🐖', '🐏', '🐑', '🐐', '🦌', '🐕', '🐈',
        '🦚', '🦜', '🦢', '🦩', '🕊️', '🐇', '🦝', '🐿️', '🦔', '🍎', '🍐', '🍊',
        '🍋', '🍌', '🍉', '🍇', '🍓', '🫐', '🍈', '🍒', '🍑', '🥭', '🍍', '🥥',
        '🥝', '🍅', '🥑', '🥦', '🥒', '🌶️', '🌽', '🥕', '🥔', '🥐', '🍞', '🥖',
        '🧀', '🥚', '🍳', '🥞', '🧇', '🥓', '🥩', '🍗', '🍖', '🌭', '🍔', '🍟',
        '🍕', '🥪', '🥙', '🌮', '🌯', '🥗', '🍝', '🍜', '🍲', '🍛', '🍣', '🍱',
        '🥟', '🍤', '🍙', '🍚', '🍘', '🍥', '🥮', '🍢', '🍡', '🍧', '🍨', '🍦',
        '🥧', '🧁', '🍰', '🎂', '🍮', '🍭', '🍬', '🍫', '🍿', '🍩', '🍪', '🍯',
        '🥛', '☕', '🫖', '🍵', '🧃', '🥤', '🧋', '🍺', '🍻', '🥂', '🍷', '🍹',
      ],
    },
    {
      'icon': '⚽',
      'label': 'খেলা ও ভ্রমণ',
      'emojis': [
        '⚽', '🏀', '🏈', '⚾', '🥎', '🎾', '🏐', '🏉', '🎱', '🏓', '🏸', '🏒',
        '🏏', '🥅', '⛳', '🏹', '🎣', '🥊', '🥋', '🛹', '⛸️', '🎿', '🏂', '🏋️',
        '🤸', '⛹️', '🤺', '🤾', '🏌️', '🏇', '🏄', '🏊', '🚣', '🧗', '🚴', '🏆',
        '🥇', '🥈', '🥉', '🏅', '🎖️', '🎫', '🎪', '🎭', '🎨', '🎬', '🎤', '🎧',
        '🎼', '🎹', '🥁', '🎷', '🎺', '🎸', '🎻', '🎲', '♟️', '🎯', '🎳', '🎮',
        '🎰', '🧩', '🚗', '🚕', '🚙', '🚌', '🏎️', '🚓', '🚑', '🚒', '🚐', '🚚',
        '🚜', '🛴', '🚲', '🛵', '🏍️', '🛺', '🚨', '🚃', '🚄', '🚅', '🚆', '🚇',
        '✈️', '🛫', '🛬', '🛰️', '🚀', '🛸', '🚁', '⛵', '🚤', '🛳️', '🚢', '⚓',
        '🗽', '🗼', '🏰', '🏟️', '🎡', '🎢', '🏖️', '🏝️', '🌋', '⛰️', '🏔️', '🏕️',
        '🏠', '🏡', '🏢', '🏥', '🏦', '🏨', '🏫', '💒', '⛪', '🕌', '🕋',
      ],
    },
    {
      'icon': '🇧🇩',
      'label': 'সিম্বল ও পতাকা',
      'emojis': [
        '💯', '🔥', '✨', '🌟', '⭐', '💫', '⚡', '💥', '💢', '💦', '💨', '💣',
        '💬', '💭', '💤', '🎵', '🎶', '✔️', '✅', '❌', '❓', '❗', '‼️', '⁉️',
        '🔴', '🟠', '🟡', '🟢', '🔵', '🟣', '⚫', '⚪', '🟤', '🔺', '🔻', '🔶',
        '🔷', '🔔', '📣', '📢', '♠️', '♣️', '♥️', '♦️', '🃏', '🇧🇩', '🇮🇳', '🇵🇰',
        '🇸🇦', '🇦🇪', '🇺🇸', '🇬🇧', '🇨🇦', '🇦🇺', '🇯🇵', '🇰🇷', '🇨🇳', '🇹🇷', '🇲🇾', '🇸🇬',
        '🇶🇦', '🇰🇼', '🇴🇲', '🇧🇭', '🇩🇪', '🇫🇷', '🇮🇹', '🇪🇸', '🇧🇷', '🇦🇷', '🇵🇸',
      ],
    },
  ];

  @override
  void dispose() {
    _keyboardCtrl.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  void _chooseEmoji(String raw) {
    if (_pickingDone) return;
    final emoji = raw.trim();
    if (emoji.isEmpty) return;
    _pickingDone = true;

    _recentEmojis.remove(emoji);
    _recentEmojis.insert(0, emoji);
    if (_recentEmojis.length > 36) {
      _recentEmojis.removeLast();
    }

    HapticFeedback.selectionClick();
    Navigator.pop(context);
    widget.onSelected(emoji);
  }

  void _onKeyboardInput(String val) {
    final trimmed = val.trim();
    if (trimmed.isEmpty) return;

    // সাধারণ ইংরেজি বা বাংলা অক্ষর/সংখ্যা টাইপ করলে তা বাদ দিয়ে শুধু ইমোজি গ্রহণ করবে
    final isPlainAscii = RegExp(r'^[a-zA-Z0-9.,?!@#$%^&*()_+\-=\[\]{};:"\\|<>\/~`\s]+$').hasMatch(trimmed);
    final isBanglaLetters = RegExp(r'^[\u0980-\u09FF\s]+$').hasMatch(trimmed);

    if (isPlainAscii || isBanglaLetters) {
      _keyboardCtrl.clear();
      return;
    }

    // কীবোর্ড থেকে যেকোনো ইমোজিতে চাপ দেওয়ার সাথে সাথেই অটো সেট হয়ে যাবে
    _chooseEmoji(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final activeList = _selectedCategory == 0
        ? _recentEmojis
        : (_categories[_selectedCategory]['emojis'] as List);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.56,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Quick Reaction নির্বাচন করুন',
              style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),

            // ফোনের মূল কীবোর্ড থেকে যেকোনো ইমোজি সরাসরি সেট করার ইনপুট বার
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _keyboardCtrl,
                      focusNode: _keyboardFocus,
                      onChanged: _onKeyboardInput,
                      style: const TextStyle(color: Colors.white, fontSize: 20),
                      decoration: InputDecoration(
                        hintText: 'ফোনের কীবোর্ড থেকে যেকোনো ইমোজি চাপুন...',
                        hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                        prefixIcon: const Icon(Icons.emoji_emotions_outlined, color: Color(0xFF29B6F6)),
                        filled: true,
                        fillColor: const Color(0xFF0D1116),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Colors.white12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Colors.white12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF29B6F6), width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFF0084FF),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _keyboardFocus.requestFocus(),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.keyboard_alt_rounded, color: Colors.white, size: 24),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // ক্যাটাগরি ট্যাব বার
            SizedBox(
              height: 40,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _categories.length,
                itemBuilder: (context, idx) {
                  final cat = _categories[idx] as Map;
                  final selected = idx == _selectedCategory;
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedCategory = idx);
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: selected ? const Color(0xFF0084FF).withAlpha(55) : const Color(0xFF1D242C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selected ? const Color(0xFF0084FF) : Colors.white10,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(cat['icon'].toString(), style: const TextStyle(fontSize: 16)),
                          const SizedBox(width: 6),
                          Text(
                            cat['label'].toString(),
                            style: TextStyle(
                              color: selected ? Colors.white : Colors.white70,
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 8),
            const Divider(height: 1, color: Colors.white10),

            // সব ইমোজির গ্রিড লিস্ট
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: activeList.length,
                itemBuilder: (context, i) {
                  final emoji = activeList[i].toString();
                  final isCurrent = emoji == widget.currentEmoji;
                  return GestureDetector(
                    onTap: () => _chooseEmoji(emoji),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isCurrent ? const Color(0xFF0084FF).withAlpha(65) : const Color(0xFF1B2129),
                        borderRadius: BorderRadius.circular(12),
                        border: isCurrent ? Border.all(color: const Color(0xFF0084FF), width: 1.6) : null,
                      ),
                      child: Text(
                        emoji,
                        style: const TextStyle(fontSize: 25),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Firestore-এ কুইক রিয়াকশন সেভ ও সিস্টেম নোটিশ পাঠানোর হেল্পার
class QuickReactionService {
  static Future updateChatQuickReaction({
    required String chatId,
    required String senderId,
    required String emoji,
  }) async {
    final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
    await chatRef.set({'quickReaction': emoji}, SetOptions(merge: true));
    await chatRef.collection('messages').add({
      'senderId': senderId,
      'text': 'You set the quick reaction to $emoji',
      'type': 'system_reaction',
      'timestamp': FieldValue.serverTimestamp(),
    });
  }
}
