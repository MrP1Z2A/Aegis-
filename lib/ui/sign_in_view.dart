import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/google_auth.dart';
import 'link_dialog.dart';

/// Signs in, after a one-time setup of the user's own Google client.
class SignInView extends StatefulWidget {
  const SignInView({super.key, required this.auth});

  final GoogleAuth auth;

  @override
  State<SignInView> createState() => _SignInViewState();
}

class _SignInViewState extends State<SignInView> {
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
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...widget.auth.isConfigured ? _signIn(context) : _setup(context),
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

  List<Widget> _signIn(BuildContext context) {
    final busy = widget.auth.isSigningIn;
    return [
      Text(
        'See your Google Drive videos here',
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
      'Connect your Google Drive',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const SizedBox(height: 8),
    const Text(
      'Google asks every app for its own client ID. Create a free one of type '
      '"Desktop app" once, and use it on both your PC and your phone. The '
      'README has the steps. Public links work without this.',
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
