/// Choose a landing page only after AuthService has verified the Django role.
String homeRouteForRole(String role) => switch (role) {
  'ADMIN' => '/admin/overview',
  'RECRUITER' => '/recruiter/command-deck',
  'CANDIDATE' => '/candidate/home',
  _ => '/login/role',
};
