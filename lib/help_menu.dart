// help_menu.dart
import 'package:flutter/material.dart';
import 'full_screen_video_player.dart';
import 'localization.dart';
import 'inactivity_service.dart';

class HelpMenu extends StatelessWidget {
  final VoidCallback onCallForHelp;
  final VoidCallback onPlayHelpVideo;
  final VoidCallback onChangeLanguage;
  final VoidCallback onSetVolume;

  const HelpMenu({
    super.key,
    required this.onCallForHelp,
    required this.onPlayHelpVideo,
    required this.onChangeLanguage,
    required this.onSetVolume,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E88E5), Color(0xFF0D47A1)],
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.4),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Title
            Text(
              AppLocalizations.of(context)?.translate('help') ?? 'Help',
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 30),

            // Help Movie Option
            _buildOption(
              context,
              icon: Icons.play_circle_filled,
              title: AppLocalizations.of(context)?.translate('help_movie') ?? 'Help Movie',
              subtitle: AppLocalizations.of(context)?.translate('watch_instruction_video') ?? 'Watch instructional video',
              onTap: () {
                Navigator.pop(context);
                onPlayHelpVideo();
              },
            ),

            const SizedBox(height: 12),

            // Call for Help Option
            _buildOption(
              context,
              icon: Icons.support_agent,
              title: AppLocalizations.of(context)?.translate('call_for_help') ?? 'Call for Help',
              subtitle: AppLocalizations.of(context)?.translate('request_staff_assistance') ?? 'Request staff assistance',
              onTap: () {
                Navigator.pop(context);
                onCallForHelp();
              },
            ),

            const SizedBox(height: 12),

            // Change Language Option
            _buildOption(
              context,
              icon: Icons.language,
              title: AppLocalizations.of(context)?.translate('change_language') ?? 'Change Language',
              subtitle: AppLocalizations.of(context)?.translate('select_preferred_language') ?? 'Select your preferred language',
              onTap: () {
                Navigator.pop(context);
                onChangeLanguage();
              },
            ),

            const SizedBox(height: 12),

            // Set Volume Option
            _buildOption(
              context,
              icon: Icons.volume_up,
              title: AppLocalizations.of(context)?.translate('set_volume') ?? 'Set Volume',
              subtitle: AppLocalizations.of(context)?.translate('adjust_sound_level') ?? 'Adjust sound level',
              onTap: () {
                Navigator.pop(context);
                onSetVolume();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
          ),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 40),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.white.withOpacity(0.85),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white70),
            ],
          ),
        ),
      ),
    );
  }
}