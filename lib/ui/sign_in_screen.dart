import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/google_auth.dart';
import 'common.dart';

/// Signs in, after a one-time setup of the user's own Google client.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.auth});

  final GoogleAuth auth;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// Pasting the whole downloaded JSON file fills in both fields.
  void _onIdChanged(String text) {
    final client = GoogleAuth.parseClientJson(text);
    if (client == null) return;
    _id.text = client.id;
    _secret.text = client.secret;
  }

  Future<void> _save() async {
    final id = _id.text.trim();
    if (!id.endsWith('.apps.googleusercontent.com')) {
      setState(
        () => _error =
            'The client ID should end with .apps.googleusercontent.com',
      );
      return;
    }
    await _run(() => widget.auth.saveClient(id, _secret.text.trim()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Google account')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.auth,
        builder: (context, _) => PageList(
          children: [
            ...!widget.auth.isConfigured
                ? _setup(context)
                : widget.auth.isSignedIn
                ? _signedIn(context)
                : _signIn(context),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  List<Widget> _signedIn(BuildContext context) => [
    Text(
      'Your Google Drive is connected',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const SizedBox(height: 8),
    const Text(
      'You can add private course folders now. Aegis can only read your files.',
    ),
    const SizedBox(height: 20),
    OutlinedButton(
      onPressed: () => _run(widget.auth.signOut),
      child: const Text('Sign out'),
    ),
  ];

  List<Widget> _signIn(BuildContext context) {
    final busy = widget.auth.isSigningIn;
    return [
      Text(
        'Sign in with your Google account',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      const Text(
        'Your browser opens for the Google sign-in. Aegis can only read your '
        'files; it cannot change or delete them.',
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: busy ? null : () => _run(widget.auth.signIn),
        child: Text(
          busy ? 'Finish signing in in your browser' : 'Sign in with Google',
        ),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: busy
            ? widget.auth.cancelSignIn
            : () => _run(widget.auth.clearClient),
        child: Text(busy ? 'Cancel' : 'Change client ID'),
      ),
    ];
  }

  List<Widget> _setup(BuildContext context) => [
    Text(
      'Connect your Google account',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const SizedBox(height: 8),
    const Text(
      'Shared folders open without this, but Google pauses lessons that are '
      'opened too often through a shared link. With your own account that '
      'happens far less, and private folders open too. Google asks every app '
      'for its own client ID. Create a '
      'free one of type "Desktop app" once, and use it on your PC and your '
      'Android device. The README has the steps.',
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => launchUrl(
          Uri.https('console.cloud.google.com', '/auth/clients'),
          mode: LaunchMode.externalApplication,
        ),
        child: const Text('Open Google Cloud Console'),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _id,
      onChanged: _onIdChanged,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        labelText: 'Client ID, or the whole JSON file',
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _secret,
      obscureText: true,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        labelText: 'Client secret',
      ),
    ),
    const SizedBox(height: 16),
    FilledButton(onPressed: _save, child: const Text('Save')),
  ];
}
