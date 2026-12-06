import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/pin_lock_screen.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';

class Spalshscreen extends StatefulWidget {
  const Spalshscreen({super.key});

  @override
  State<Spalshscreen> createState() => _SpalshscreenState();
}

class _SpalshscreenState extends State<Spalshscreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  Timer? _navigationTimer;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _scaleAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeIn,
    );
    _controller.forward();

    _navigationTimer = Timer(const Duration(milliseconds: 1700), () {
      if (!mounted) return;
      final hasPin = Hive.isBoxOpen(NoteMetadataStore.boxName) &&
          NoteMetadataStore.getPinCode() != null;
      if (hasPin) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (pinContext) => PinLockScreen(
              onUnlocked: () {
                if (pinContext.mounted) {
                  Navigator.of(pinContext).pushReplacementNamed('/home');
                }
              },
            ),
          ),
        );
      } else {
        Navigator.pushReplacementNamed(context, '/home');
      }
    });
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = KittyPalette.of(context);

    return Scaffold(
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: ScaleTransition(
          scale: _scaleAnimation,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: palette.cream,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: palette.borderColor, width: 1.5),
                  ),
                  child: const KittyIllustration(
                    mood: KittyMood.happy,
                    size: 108,
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  "Note P n P",
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
