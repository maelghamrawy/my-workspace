import 'package:equatable/equatable.dart';

import '../../../core/storage/auth_tokens.dart';
import 'app_user.dart';

/// Result of register / login: the user plus the issued tokens.
class AuthSession extends Equatable {
  const AuthSession({required this.user, required this.tokens});

  final AppUser user;
  final AuthTokens tokens;

  @override
  List<Object?> get props => [user, tokens];
}
