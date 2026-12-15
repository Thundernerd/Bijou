import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../data/account/account.dart';
import '../../widgets/common.dart';
import 'account_sheet.dart' show AccountField, AccountSubmit;

/// The first start of a build without an account server of its own: asks for one, or goes on
/// without accounts. Then [then].
class ServerSetupPage extends StatelessWidget {
  const ServerSetupPage({super.key, required this.then});
  final Widget Function() then;

  void _goOn(BuildContext context) => Navigator.of(context).pushReplacement(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (_, _, _) => then(),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: VyseColors.bg,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ServerForm(
              title: 'Connect to your server',
              blurb:
                  'Accounts keep My List, history and settings in step across your devices. '
                  'They live on a VyseTV account server, such as one you run yourself.',
              done: () => _goOn(context),
              skipLabel: 'Continue without an account',
              onSkip: () async {
                await AccountServer.skip();
                if (context.mounted) _goOn(context);
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// Settings > Account > Server: change the account server, or stop using one.
Future<void> showServerSheet(BuildContext context) {
  Widget body(BuildContext context) => ServerForm(
    title: 'Account server',
    blurb: 'Changing it signs every profile on this device out.',
    done: () => Navigator.of(context).pop(),
    closable: true,
    skipLabel: Account.hasServer ? 'Stop using a server' : null,
    onSkip: () async {
      await Account.useServer('');
      if (context.mounted) Navigator.of(context).pop();
    },
  );
  if (Layout.isPhone(context)) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: VyseColors.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(child: body(context)),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .65),
    builder: (context) => Dialog(
      backgroundColor: VyseColors.bg,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: VyseColors.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(child: body(context)),
      ),
    ),
  );
}

/// An address field that checks the server before it is used: [done] once this device uses it.
class ServerForm extends StatefulWidget {
  const ServerForm({super.key, required this.title, required this.blurb, required this.done, this.skipLabel, this.onSkip, this.closable = false});
  final String title;
  final String blurb;
  final VoidCallback done;

  /// The second way out (no server), under the button; none without a label.
  final String? skipLabel;
  final Future<void> Function()? onSkip;
  final bool closable;

  @override
  State<ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends State<ServerForm> {
  late final _address = TextEditingController(text: AccountServer.address.value.isNotEmpty ? AccountServer.address.value : AccountServer.builtIn);
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _address.addListener(() {
      if (_error != null) setState(() => _error = null);
    });
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    final address = AccountServer.normalize(_address.text);
    if (address == null) {
      setState(() => _error = AccountServer.describe(ServerProblem.invalid));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await AccountServer.check(address);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _error = AccountServer.describe(problem);
      });
      return;
    }
    await Account.useServer(address);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(
      context,
      Text('Using $address', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: Icons.check_circle_rounded,
    );
    widget.done();
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSkip?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(phone ? 20 : 30, phone ? 14 : 26, phone ? 20 : 30, phone ? 22 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: LinearGradient(colors: [VyseColors.accent, VyseColors.accent.withValues(alpha: .55)]),
                  boxShadow: [BoxShadow(color: VyseColors.accent.withValues(alpha: .35), blurRadius: 16)],
                ),
                child: const Icon(Icons.dns_rounded, color: Colors.black),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(widget.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: -.4)),
              ),
              if (widget.closable && !phone)
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: VyseColors.textDim),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(widget.blurb, style: TextStyle(fontSize: 13, height: 1.4, color: VyseColors.textDim)),
          const SizedBox(height: 20),
          AccountField(
            controller: _address,
            label: 'Server address',
            hint: 'https://accounts.example.com',
            icon: Icons.link_rounded,
            keyboard: TextInputType.url,
            autofocus: !phone,
            onSubmit: _connect,
          ),
          ListenableBuilder(
            listenable: _address,
            builder: (context, _) => _address.text.trim().startsWith('http://')
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                    child: Text('Without https, your password crosses the network unencrypted.', style: TextStyle(fontSize: 12, color: VyseColors.textDim)),
                  )
                : const SizedBox.shrink(),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _error == null
                ? const SizedBox(width: double.infinity)
                : Container(
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: const Color(0xFFFF4D4F).withValues(alpha: .12),
                      border: Border.all(color: const Color(0xFFFF4D4F).withValues(alpha: .3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFFF8A8C)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(fontSize: 13, color: Color(0xFFFFB3B4), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 20),
          ListenableBuilder(
            listenable: _address,
            builder: (context, _) => AccountSubmit(label: 'Connect', busy: _busy, enabled: !_busy && _address.text.trim().isNotEmpty, onTap: _connect),
          ),
          if (widget.skipLabel != null) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _skip,
                child: Text(
                  widget.skipLabel!,
                  style: TextStyle(fontWeight: FontWeight.w800, color: VyseColors.textDim),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
