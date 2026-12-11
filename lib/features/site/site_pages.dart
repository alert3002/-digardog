import 'package:flutter/material.dart';

import 'site_menu.dart';

export 'cart_screen.dart';
export 'courier_screen.dart';
export 'discounts_screen.dart';
export 'home_screen.dart';
export 'order_success_screen.dart';
export 'points_screen.dart';
export 'profile_screen.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({required this.locationId, this.discountsOnly = false, super.key});
  final int locationId;
  final bool discountsOnly;

  @override
  Widget build(BuildContext context) => SiteMenuPage(locationId: locationId, discountsOnly: discountsOnly);
}
