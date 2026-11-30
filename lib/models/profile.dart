import 'package:google_sign_in/google_sign_in.dart';

class Profile {
  final String id;
  final String email;
  final String? displayName;
  final String? photoUrl;

  const Profile({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  factory Profile.fromAccount(GoogleSignInAccount account) => Profile(
    id: account.id,
    email: account.email,
    displayName: account.displayName,
    photoUrl: account.photoUrl,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'displayName': displayName,
    'photoUrl': photoUrl,
  };

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as String,
    email: json['email'] as String,
    displayName: json['displayName'] as String?,
    photoUrl: json['photoUrl'] as String?,
  );
}
