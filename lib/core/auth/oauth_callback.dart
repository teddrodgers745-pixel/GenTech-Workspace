/// The OS browser sends a relative request target to the loopback server.
/// Only accept an unambiguous response to the current PKCE challenge.
bool validCallback(Uri uri, String redirect, String expectedState) {
  final target = Uri.parse(redirect);
  if (expectedState.isEmpty ||
      uri.path != target.path ||
      (uri.hasAuthority && uri.authority != target.authority) ||
      (uri.hasScheme && uri.scheme != target.scheme)) return false;
  final fields = uri.queryParametersAll;
  bool single(String name) =>
      fields[name]?.length == 1 && fields[name]!.single.trim().isNotEmpty;
  return single('state') &&
      fields['state']!.single == expectedState &&
      !fields.containsKey('key') &&
      !fields.containsKey('api_key') &&
      !fields.containsKey('access_token') &&
      (single('code') && !fields.containsKey('error') ||
          single('error') && !fields.containsKey('code'));
}
