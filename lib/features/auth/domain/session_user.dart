import '../../../core/domain/enums.dart';

class SessionUser {
  final String id;
  final String fullName;
  final String email;
  final RoleType profile;
  final bool emailVerified;

  static bool isAssistedIdentity(RoleType profile, String email) =>
      profile == RoleType.elder &&
      email.toLowerCase().endsWith('@assisted.agecare.invalid');

  bool get isAssisted => isAssistedIdentity(profile, email);
  bool get canUseCircle => emailVerified || isAssisted;

  const SessionUser(
      {required this.id,
      required this.fullName,
      required this.email,
      required this.profile,
      required this.emailVerified});

  factory SessionUser.fromJson(Map<String, dynamic> json) => SessionUser(
        id: json['user_id'] as String,
        fullName: json['full_name'] as String,
        email: json['email'] as String,
        profile: RoleType.fromApi(json['profile_role'] as String),
        emailVerified: json['email_verified'] == true,
      );
}

extension RoleLabel on RoleType {
  String get label => switch (this) {
        RoleType.family => 'Familiar',
        RoleType.caregiver => 'Cuidador',
        RoleType.doctor => 'Médico',
        RoleType.elder => 'Adulto mayor',
      };
}
