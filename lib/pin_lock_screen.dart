import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';

class PinLockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const PinLockScreen({super.key, required this.onUnlocked});

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  String _enteredPin = '';
  String? _error;

  void _onDigit(String digit) {
    if (_enteredPin.length >= 4) return;
    setState(() {
      _error = null;
      _enteredPin += digit;
    });
    if (_enteredPin.length == 4) {
      final expected = NoteMetadataStore.getPinCode();
      if (expected == null || _enteredPin == expected) {
        widget.onUnlocked();
      } else {
        setState(() {
          _error = 'Incorrect PIN. Try again.';
          _enteredPin = '';
        });
      }
    }
  }

  void _onBackspace() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = KittyPalette.of(context);

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0.0, constraints.maxHeight - 32),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const KittyAvatar(size: 72, mood: KittyMood.peek),
                const SizedBox(height: 16),
                Text(
                  'Unlock Note P n P',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Enter your 4-digit study PIN',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.secondaryText,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (i) {
                    final filled = i < _enteredPin.length;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            filled ? palette.primaryGinger : Colors.transparent,
                        border: Border.all(
                          color: _error != null
                              ? palette.error
                              : palette.primaryGinger,
                          width: 2,
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 20,
                  child: _error != null
                      ? Text(
                          _error!,
                          style: TextStyle(color: palette.error, fontSize: 13),
                        )
                      : null,
                ),
                const SizedBox(height: 16),
                for (final row in const [
                  ['1', '2', '3'],
                  ['4', '5', '6'],
                  ['7', '8', '9'],
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: row
                          .map((d) => _PinKey(label: d, onTap: () => _onDigit(d)))
                          .toList(),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      const SizedBox(width: 68, height: 68),
                      _PinKey(label: '0', onTap: () => _onDigit('0')),
                      SizedBox(
                        width: 68,
                        height: 68,
                        child: IconButton(
                          onPressed: _onBackspace,
                          icon: const Icon(Icons.backspace_outlined),
                        ),
                      ),
                    ],
                  ),
                ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinKey extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PinKey({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    return SizedBox(
      width: 68,
      height: 68,
      child: Material(
        color: palette.secondaryBackground,
        shape: CircleBorder(
          side: BorderSide(color: palette.borderColor, width: 1),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
