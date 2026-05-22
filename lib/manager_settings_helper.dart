// manager_settings_helper.dart

import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:convert';
import 'localization.dart';
import 'inactivity_service.dart';
import 'wifi_setting.dart'; // adjust import to your project

class ManagerSettingsHelper {
  static final ManagerSettingsHelper instance = ManagerSettingsHelper._();
  ManagerSettingsHelper._();

  bool isDialogShowing = false;

  // ─── Entry point: call this from any class ────────────────────────────────
  void showManagerSettingsDialog({
    required BuildContext context,
    VoidCallback? onClosed,       // resume polling, refocus barcode, etc.
    VoidCallback? onAfterWifiNav, // after returning from WifiSettingPage
  }) {
    if (!context.mounted) return;

    isDialogShowing = true;

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      transitionBuilder: (ctx, animation, _, child) => ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: FadeTransition(opacity: animation, child: child),
      ),
      pageBuilder: (ctx, _, __) => _ManagerSettingsDialog(
        onClosed: () {
          isDialogShowing = false;
          onClosed?.call();
        },
        onAfterWifiNav: () {
          isDialogShowing = false;
          onAfterWifiNav?.call();
        },
        onRebootConfirmed: () {
          isDialogShowing = false;
          _showRebootLoadingAndExecute(context: context, onCompleted: onClosed);
        },
      ),
    );
  }

  // ─── Reboot loading dialog + execute ─────────────────────────────────────
  void _showRebootLoadingAndExecute({
    required BuildContext context,
    VoidCallback? onCompleted,
  }) {
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (ctx, _, __) => WillPopScope(
        onWillPop: () async => false,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1976D2), Color(0xFF0D47A1)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 60,
                  height: 60,
                  child: CircularProgressIndicator(
                    strokeWidth: 5,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  AppLocalizations.of(ctx)?.translate('rebooting') ?? 'Rebooting...',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(ctx)?.translate('please_wait') ?? 'Please wait',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white.withOpacity(0.8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Future.delayed(const Duration(seconds: 2), () async {
      await rebootSystem();
      // Only reached if reboot fails
      onCompleted?.call();
    });
  }

  // ─── System reboot ────────────────────────────────────────────────────────
  Future<void> rebootSystem() async {
    try {
      final process = await Process.start(
        'sudo', ['-S', '/sbin/reboot'],
        environment: Platform.environment,
      );
      process.stdin.writeln('Asmsaf1657\$');
      await process.stdin.flush();

      final exitCode = await process.exitCode;
      print('Exit Code: $exitCode');
      print('Stdout: ${await process.stdout.transform(utf8.decoder).join()}');
      print('Stderr: ${await process.stderr.transform(utf8.decoder).join()}');
      if (exitCode != 0) print('Reboot failed with exit code $exitCode');
    } catch (e) {
      print('Error during reboot: $e');
    }
  }
}

// ─── Private dialog widget ────────────────────────────────────────────────────
// Kept private so callers only ever go through ManagerSettingsHelper.instance

class _ManagerSettingsDialog extends StatelessWidget {
  final VoidCallback onClosed;
  final VoidCallback onAfterWifiNav;
  final VoidCallback onRebootConfirmed;

  const _ManagerSettingsDialog({
    required this.onClosed,
    required this.onAfterWifiNav,
    required this.onRebootConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 650, minWidth: 600),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1976D2), Color(0xFF0D47A1)],
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 5),

                // ── Header ────────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 20),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.settings,
                            color: Colors.white, size: 32),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        AppLocalizations.of(context)
                                ?.translate('manager_settings') ??
                            'Manager Settings',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Options ───────────────────────────────────────────────
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.95),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // WiFi
                      _SettingOptionTile(
                        icon: Icons.wifi,
                        iconColor: Colors.blue.shade600,
                        title: AppLocalizations.of(context)
                                ?.translate('wifi_settings') ??
                            'WiFi Settings',
                        subtitle: AppLocalizations.of(context)
                                ?.translate('configure_network_connection') ??
                            'Configure network connection',
                        onTap: () {
                          InactivityService().reset();
                          Navigator.pop(context); // close this dialog
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => WifiSettingPage()),
                          ).then((_) => onAfterWifiNav());
                        },
                      ),

                      const SizedBox(height: 12),

                      // Reboot
                      _SettingOptionTile(
                        icon: Icons.restart_alt,
                        iconColor: Colors.red.shade600,
                        title: AppLocalizations.of(context)
                                ?.translate('reboot_system') ??
                            'Reboot System',
                        subtitle: AppLocalizations.of(context)
                                ?.translate('restart_the_application') ??
                            'Restart the application',
                        onTap: () {
                          InactivityService().reset();
                          _showRebootConfirmation(context);
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),
              ],
            ),

            // ── Close (X) button ──────────────────────────────────────────
            Positioned(
              top: 0,
              right: 0,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    InactivityService().reset();
                    Navigator.pop(context);
                    onClosed();
                  },
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    width: 55,
                    height: 55,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.4), width: 2),
                    ),
                    child: const Icon(Icons.close, color: Colors.white, size: 35),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Reboot confirmation (shown on top of this dialog) ─────────────────────
  void _showRebootConfirmation(BuildContext parentContext) {
    showGeneralDialog(
      context: parentContext,
      barrierDismissible: false,
      barrierLabel: MaterialLocalizations.of(parentContext).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      transitionBuilder: (ctx, animation, _, child) => ScaleTransition(
        scale: Tween<double>(begin: 0.8, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: FadeTransition(opacity: animation, child: child),
      ),
      pageBuilder: (ctx, _, __) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 500, minWidth: 400),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1976D2), Color(0xFF0D47A1)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          padding: const EdgeInsets.all(24),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),

                  // Warning icon
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade400,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.orange.withOpacity(0.4),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.warning_rounded,
                        color: Colors.white, size: 40),
                  ),

                  const SizedBox(height: 20),

                  Text(
                    AppLocalizations.of(ctx)?.translate('confirm_reboot') ??
                        'Confirm Reboot',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 20),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.95),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      AppLocalizations.of(ctx)
                              ?.translate('reboot_confirmation_message') ??
                          'Are you sure you want to reboot the system?',
                      style: const TextStyle(
                          fontSize: 16, color: Colors.black87, height: 1.5),
                      textAlign: TextAlign.center,
                    ),
                  ),

                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        InactivityService().reset();
                        Navigator.pop(ctx);           // close reboot confirm
                        Navigator.pop(parentContext); // close settings dialog
                        onRebootConfirmed();          // trigger loading + reboot
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        foregroundColor: Colors.white,
                        elevation: 5,
                        shadowColor: Colors.red.withOpacity(0.5),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        AppLocalizations.of(ctx)?.translate('reboot') ?? 'Reboot',
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),

              // Close (X)
              Positioned(
                top: 0,
                right: 0,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      InactivityService().reset();
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(25),
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(25),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.4), width: 2),
                      ),
                      child: const Icon(Icons.close,
                          color: Colors.white, size: 30),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Reusable setting row tile ────────────────────────────────────────────────

class _SettingOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.grey.shade50, Colors.grey.shade100],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 5,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      iconColor.withOpacity(0.15),
                      iconColor.withOpacity(0.08),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: iconColor.withOpacity(0.2), width: 1),
                ),
                child: Icon(icon, color: iconColor, size: 42),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          letterSpacing: -0.3,
                        )),
                    const SizedBox(height: 4),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 18,
                            color: Colors.grey.shade600,
                            height: 1.3)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.arrow_forward_ios,
                    color: Colors.grey.shade600, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}