import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/invites/invite_link.dart';
import '../../core/invites/pending_invite.dart';
import '../../core/network/app_exception.dart';
import '../../core/network/app_exception_l10n.dart';
import '../../core/router/app_routes.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../auth/presentation/providers/auth_controller.dart';
import '../auth/presentation/widgets/form_error_banner.dart';
import '../shopping/presentation/shopping_controller.dart';

/// Join screen opened by deep links (`/join?token=` / `?code=`) or manually.
class JoinInviteScreen extends ConsumerStatefulWidget {
  const JoinInviteScreen({
    this.initialToken,
    this.initialCode,
    super.key,
  });

  final String? initialToken;
  final String? initialCode;

  @override
  ConsumerState<JoinInviteScreen> createState() => _JoinInviteScreenState();
}

class _JoinInviteScreenState extends ConsumerState<JoinInviteScreen> {
  late final TextEditingController _code;
  var _saving = false;
  var _autoTried = false;
  String? _error;
  String? _token;

  @override
  void initState() {
    super.initState();
    final pending = ref.read(pendingInviteProvider);
    _token = (widget.initialToken?.trim().isNotEmpty ?? false)
        ? widget.initialToken!.trim().toLowerCase()
        : pending?.token;
    final code = (widget.initialCode?.trim().isNotEmpty ?? false)
        ? widget.initialCode!.trim()
        : pending?.code;
    _code = TextEditingController(text: code ?? '');
    Future<void>.microtask(_maybeAutoJoin);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _maybeAutoJoin() async {
    if (_autoTried) return;
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated || auth.needsDisplayName) return;
    if ((_token == null || _token!.isEmpty) && _code.text.trim().isEmpty) {
      return;
    }
    _autoTried = true;
    await _submit();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (prev, next) {
      if (next.isAuthenticated &&
          !next.needsDisplayName &&
          !(prev?.isAuthenticated ?? false)) {
        _maybeAutoJoin();
      }
    });

    final auth = ref.watch(authControllerProvider);
    final text = Theme.of(context).textTheme;
    final hasToken = _token != null && _token!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text('joinWorkspace.title'.tr()),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasToken
                    ? 'joinWorkspace.linkBody'.tr()
                    : 'joinWorkspace.codeBody'.tr(),
                style: text.bodyLarge,
              ),
              const SizedBox(height: AppSpacing.md),
              if (!auth.isAuthenticated) ...[
                FormErrorBanner(message: 'joinWorkspace.signInFirst'.tr()),
                const SizedBox(height: AppSpacing.md),
                PrimaryButton(
                  label: 'auth.signIn'.tr(),
                  onPressed: () => context.push(AppRoutes.login),
                ),
                TextButton(
                  onPressed: () => context.push(AppRoutes.register),
                  child: Text('auth.signUp'.tr()),
                ),
              ] else ...[
                if (!hasToken)
                  AppTextField(
                    controller: _code,
                    label: 'joinWorkspace.code'.tr(),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                  ),
                if (hasToken)
                  Text(
                    'joinWorkspace.ready'.tr(),
                    style: text.titleMedium,
                  ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  FormErrorBanner(message: _error!),
                ],
                const SizedBox(height: AppSpacing.md),
                PrimaryButton(
                  label: 'joinWorkspace.submit'.tr(),
                  loading: _saving,
                  onPressed: _submit,
                ),
                if (hasToken)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _token = null;
                        _error = null;
                      });
                    },
                    child: Text('joinWorkspace.useCodeInstead'.tr()),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) {
      setState(() => _error = 'joinWorkspace.signInFirst'.tr());
      return;
    }
    final token = _token?.trim();
    final code = _code.text.trim();
    if ((token == null || token.isEmpty) && code.isEmpty) {
      setState(() => _error = 'auth.required'.tr());
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (token != null && token.isNotEmpty) {
        try {
          await ref
              .read(shoppingControllerProvider.notifier)
              .joinWorkspaceByToken(token);
        } on AppException catch (error) {
          if (error.code == 'invite_link_unsupported') {
            // Go fallback: drop pending token; typed code still works.
            await ref.read(pendingInviteProvider.notifier).clear();
            if (mounted) {
              setState(() {
                _token = null;
                _error = 'joinWorkspace.linkUnsupported'.tr();
                _saving = false;
              });
            }
            return;
          }
          rethrow;
        }
      } else {
        await ref
            .read(shoppingControllerProvider.notifier)
            .joinWorkspace(code);
      }
      await ref.read(pendingInviteProvider.notifier).clear();
      if (mounted) context.go(AppRoutes.workspaces);
    } on AppException catch (error) {
      // Definitive join failure — do not keep retrying a bad pending invite.
      await ref.read(pendingInviteProvider.notifier).clear();
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.userMessage;
        });
      }
    }
  }
}

/// Persists a deep-link credential and navigates to the join screen.
Future<void> openInviteCredential({
  required PendingInviteNotifier pending,
  required GoRouter router,
  required InviteCredential credential,
}) async {
  if (credential.isEmpty) return;
  await pending.set(credential);
  final query = <String, String>{};
  if (credential.hasToken) query['token'] = credential.token!;
  if (credential.hasCode) query['code'] = credential.code!.trim();
  router.go(Uri(path: AppRoutes.join, queryParameters: query).toString());
}
