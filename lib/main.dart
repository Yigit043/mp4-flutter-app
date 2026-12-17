// Digi Artist - Mini Project 4 (EE471), Flutter mobile app.
//
// Art Studio : prompt box + paint button  -> backend server 1 (local PC)  /api/image
//              colorize button             -> backend server 2 (cloud VM) /get/resolution
//                                                                         /convert/grayscale
// Chat Studio: mic button (speech to text on the phone) + message box + send button
//                                          -> backend server 1 (local PC)  /api/chat
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;

// Default addresses. Both can be changed in the app with the settings button.
const String defaultLocalServer = 'http://192.168.137.1:5000'; // my PC (Windows mobile hotspot)
const String defaultCloudServer = 'http://158.158.126.67:8000'; // the cloud VM (Azure)

// Colours of the Mini Project 3 design.
const Color bg = Color(0xFF0F1020);
const Color panel = Color(0xFF181A2E);
const Color field = Color(0xFF10111F);
const Color line = Color(0xFF2F3255);
const Color textColor = Color(0xFFECEEFE);
const Color muted = Color(0xFF9A9CC4);
const Color accent = Color(0xFF8B5CF6);
const Color accent2 = Color(0xFFEC4899);
const Color userBubble = Color(0xFF3B2F7A);
const Color botBubble = Color(0xFF23253D);
const LinearGradient brandGradient = LinearGradient(colors: [accent, accent2]);

void main() => runApp(const DigiArtistApp());

class DigiArtistApp extends StatelessWidget {
  const DigiArtistApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Digi Artist',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ),
      ),
      home: const StudioPage(),
    );
  }
}

/// One line in the chat output box.
class ChatMessage {
  ChatMessage(this.role, this.content);
  final String role; // "user" or "assistant"
  final String content;
}

class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  final _promptCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();
  final _chatScroll = ScrollController();
  final _speech = stt.SpeechToText();

  String localServer = defaultLocalServer;
  String cloudServer = defaultCloudServer;

  final List<ChatMessage> _messages = [];
  Uint8List? _image; // the image on the screen
  Uint8List? _paintedImage; // the original AI image (sent to the cloud)
  String? _imageInfo; // e.g. "512 × 512 px · grayscale"

  bool _painting = false;
  bool _chatting = false;
  bool _colorizing = false;
  bool _listening = false;
  bool _speechReady = false;

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _messageCtrl.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- speech to text (on the phone)
  Future<void> _initSpeech() async {
    final ready = await _speech.initialize(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          setState(() => _listening = false);
        }
      },
      onError: (error) {
        setState(() => _listening = false);
        _toast('Speech error: ${error.errorMsg}');
      },
    );
    setState(() => _speechReady = ready);
  }

  Future<void> _toggleMic() async {
    if (!_speechReady) {
      await _initSpeech();
      if (!_speechReady) {
        _toast('Speech recognition is not available on this phone.');
        return;
      }
    }
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      localeId: 'en_US', // the chatbot answers in English
      onResult: (result) {
        setState(() {
          _messageCtrl.text = result.recognizedWords; // spoken text -> chat input box
          _messageCtrl.selection = TextSelection.collapsed(
            offset: _messageCtrl.text.length,
          );
        });
      },
    );
  }

  // ---------------------------------------------------------------- backend calls
  Future<Map<String, dynamic>> _postJson(
    String url,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final response = await http
        .post(
          Uri.parse(url),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'HTTP ${response.statusCode}');
    }
    return data;
  }

  /// Send button: the message goes to backend server 1, the reply comes back.
  Future<void> _sendMessage() async {
    final text = _messageCtrl.text.trim();
    if (text.isEmpty || _chatting) return;
    if (_listening) await _speech.stop();
    setState(() {
      _messages.add(ChatMessage('user', text));
      _messageCtrl.clear();
      _chatting = true;
    });
    _scrollChatDown();
    try {
      final history = _messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList();
      final data = await _postJson('$localServer/api/chat', {
        'history': history,
      });
      setState(
        () => _messages.add(ChatMessage('assistant', data['reply'] as String)),
      );
    } catch (e) {
      _toast('Chat failed: $e');
    } finally {
      setState(() => _chatting = false);
      _scrollChatDown();
    }
  }

  /// Paint button: the prompt goes to backend server 1, a new image comes back.
  Future<void> _paint() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty) {
      _toast('Write a prompt first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _painting = true);
    try {
      final data = await _postJson('$localServer/api/image', {'prompt': prompt});
      final bytes = base64Decode(data['image'] as String);
      setState(() {
        _image = bytes;
        _paintedImage = bytes;
        _imageInfo = 'painted in ${data['seconds']} s';
      });
    } catch (e) {
      _toast('Painting failed: $e');
    } finally {
      setState(() => _painting = false);
    }
  }

  /// Colorize button: the AI image goes to backend server 2 in the cloud.
  /// First the resolution is asked, then the grayscale version is shown.
  Future<void> _colorize() async {
    final original = _paintedImage;
    if (original == null) {
      _toast('Paint an image first.');
      return;
    }
    setState(() => _colorizing = true);
    final body = {'image': base64Encode(original)};
    try {
      final res = await _postJson(
        '$cloudServer/get/resolution',
        body,
        timeout: const Duration(seconds: 60),
      );
      final size = '${res['width']} × ${res['height']} px';
      setState(() => _imageInfo = 'resolution: $size');
      final gray = await _postJson(
        '$cloudServer/convert/grayscale',
        body,
        timeout: const Duration(seconds: 60),
      );
      setState(() {
        _image = base64Decode(gray['image'] as String);
        _imageInfo = '$size · grayscale';
      });
    } catch (e) {
      _toast('Cloud server: $e');
    } finally {
      setState(() => _colorizing = false);
    }
  }

  // ---------------------------------------------------------------- helpers
  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _scrollChatDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients) {
        _chatScroll.animateTo(
          _chatScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _openSettings() async {
    final localCtrl = TextEditingController(text: localServer);
    final cloudCtrl = TextEditingController(text: cloudServer);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Servers'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: localCtrl,
              decoration: const InputDecoration(
                labelText: 'Backend server 1 (my computer)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: cloudCtrl,
              decoration: const InputDecoration(
                labelText: 'Backend server 2 (cloud VM)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      setState(() {
        localServer = _cleanUrl(localCtrl.text);
        cloudServer = _cleanUrl(cloudCtrl.text);
      });
    }
  }

  String _cleanUrl(String url) {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _header(),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  children: [
                    _sectionTitle('Art Studio'),
                    _imageBox(),
                    const SizedBox(height: 10),
                    _promptBox(),
                    const SizedBox(height: 8),
                    _colorizeButton(),
                    const SizedBox(height: 6),
                    _sectionTitle('Chat Studio'),
                    _chatBox(),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _inputRow(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
      decoration: _boxDecoration(),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Digi Artist',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
                color: textColor,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Servers',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings, color: muted),
          ),
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: brandGradient,
            ),
            child: const Icon(Icons.palette, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 18,
            color: textColor,
            fontFamily: 'serif',
          ),
        ),
      ),
    );
  }

  Widget _imageBox() {
    return Container(
      height: 280,
      decoration: _boxDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: _painting || _colorizing
                ? const Center(child: CircularProgressIndicator())
                : _image == null
                    ? const Center(
                        child: Text(
                          'Your painting will appear here',
                          style: TextStyle(color: muted),
                        ),
                      )
                    : Image.memory(
                        _image!,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                      ),
          ),
          if (_imageInfo != null)
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xAA000000),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _imageInfo!,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _promptBox() {
    return Container(
      decoration: _boxDecoration(),
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _promptCtrl,
              minLines: 2,
              maxLines: 4,
              style: const TextStyle(color: textColor),
              decoration: const InputDecoration(
                hintText: 'Type your prompt here.',
                hintStyle: TextStyle(color: muted),
                border: InputBorder.none,
              ),
            ),
          ),
          _roundButton(
            icon: Icons.brush,
            tooltip: 'Paint',
            busy: _painting,
            onPressed: _painting ? null : _paint,
          ),
        ],
      ),
    );
  }

  Widget _colorizeButton() {
    return SizedBox(
      height: 42,
      child: OutlinedButton.icon(
        onPressed: _colorizing ? null : _colorize,
        style: OutlinedButton.styleFrom(
          foregroundColor: textColor,
          side: const BorderSide(color: line),
          backgroundColor: field,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: const Icon(Icons.filter_b_and_w),
        label: const Text('colorize'),
      ),
    );
  }

  Widget _chatBox() {
    return Container(
      height: 230,
      decoration: _boxDecoration(),
      child: _messages.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Say hello to Digi Artist, or ask it for an image prompt.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
              ),
            )
          : ListView.builder(
              controller: _chatScroll,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length + (_chatting ? 1 : 0),
              itemBuilder: (context, i) {
                if (i == _messages.length) {
                  return _bubble(const ChatMessageTyping());
                }
                return _bubble(Text.rich(_messageSpan(_messages[i])),
                    isUser: _messages[i].role == 'user');
              },
            ),
    );
  }

  TextSpan _messageSpan(ChatMessage m) {
    final isUser = m.role == 'user';
    return TextSpan(
      style: const TextStyle(color: textColor, fontSize: 14),
      children: [
        TextSpan(
          text: isUser ? 'YOU: ' : 'DIGI ARTIST: ',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        TextSpan(text: m.content),
      ],
    );
  }

  Widget _bubble(Widget child, {bool isUser = false}) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 290),
        decoration: BoxDecoration(
          color: isUser ? userBubble : botBubble,
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      ),
    );
  }

  Widget _inputRow() {
    return Row(
      children: [
        _roundButton(
          icon: _listening ? Icons.stop : Icons.mic,
          tooltip: 'Voice input',
          onPressed: _toggleMic,
          color: _listening ? Colors.redAccent : null,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            decoration: _boxDecoration(),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              controller: _messageCtrl,
              minLines: 1,
              maxLines: 3,
              style: const TextStyle(color: textColor),
              decoration: InputDecoration(
                hintText: _listening ? 'Listening…' : 'Type your message here.',
                hintStyle: const TextStyle(color: muted),
                border: InputBorder.none,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _roundButton(
          icon: Icons.send,
          tooltip: 'Send message',
          busy: _chatting,
          onPressed: _chatting ? null : _sendMessage,
        ),
      ],
    );
  }

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    bool busy = false,
    Color? color,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: color == null ? brandGradient : null,
            color: color,
          ),
          child: InkWell(
            onTap: onPressed,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Icon(icon, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _boxDecoration() {
    return BoxDecoration(
      color: field,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(16),
    );
  }
}

/// "…" shown while the chatbot is writing its answer.
class ChatMessageTyping extends StatelessWidget {
  const ChatMessageTyping({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text('DIGI ARTIST is typing…', style: TextStyle(color: muted));
  }
}
