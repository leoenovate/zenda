import 'package:flutter/material.dart';
import '../../../theme/zenda_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';

class FingerprintStep extends StatefulWidget {
  final Map<String, dynamic> formData;
  final Function(String, dynamic) onChanged;

  const FingerprintStep({
    super.key,
    required this.formData,
    required this.onChanged,
  });

  @override
  State<FingerprintStep> createState() => _FingerprintStepState();
}

class _FingerprintStepState extends State<FingerprintStep> {
  StreamSubscription<QuerySnapshot>? _fingerprintSubscription;
  bool _isScanning = false;
  String? _errorMessage;
  Timer? _timeoutTimer;
  double _timeoutProgress = 1.0;
  static const timeoutDuration = Duration(seconds: 120);
  static const timeoutTickInterval = Duration(milliseconds: 100);

  @override
  void dispose() {
    print('[Fingerprint] Disposing and cleaning up resources');
    _fingerprintSubscription?.cancel();
    _timeoutTimer?.cancel();
    super.dispose();
  }

  void _startTimeoutTimer() {
    print('[Fingerprint] Starting timeout timer: ${timeoutDuration.inSeconds} seconds');
    final totalTicks = timeoutDuration.inMilliseconds ~/ timeoutTickInterval.inMilliseconds;
    int currentTick = 0;
    
    _timeoutTimer = Timer.periodic(timeoutTickInterval, (timer) {
      if (!mounted) return;
      currentTick++;
      setState(() {
        _timeoutProgress = 1.0 - (currentTick / totalTicks);
      });
      
      // Log every 10 seconds
      if (currentTick % 100 == 0) {
        print('[Fingerprint] Progress: ${(_timeoutProgress * 100).toStringAsFixed(1)}% remaining (${(_timeoutProgress * timeoutDuration.inSeconds).round()}s)');
      }
      
      if (currentTick >= totalTicks) {
        print('[Fingerprint] Timeout timer completed');
        timer.cancel();
      }
    });
  }

  void _cancelFingerprintScan() {
    print('[Fingerprint] Scan cancelled by user');
    _fingerprintSubscription?.cancel();
    _fingerprintSubscription = null;
    _timeoutTimer?.cancel();
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
    if (mounted) {
      setState(() {
        _isScanning = false;
        _errorMessage = null;
      });
    }
  }

  Future<void> _startFingerprintScan() async {
    print('[Fingerprint] Starting scan process');
    setState(() {
      _isScanning = true;
      _errorMessage = null;
      _timeoutProgress = 1.0;
    });
    
    _startTimeoutTimer();
    
    print('[Fingerprint] Showing scanning dialog');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => WillPopScope(
        onWillPop: () async => false,
        child: AlertDialog(
          title: const Text('Fingerprint'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.fingerprint,
                  size: 60,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Place finger on sensor',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 22),
              const SizedBox(
                width: 220,
                child: LinearProgressIndicator(
                  minHeight: 4,
                  borderRadius: BorderRadius.all(Radius.circular(99)),
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.end,
          actions: [
            // Cancel is not destructive: standard outlined button.
            OutlinedButton(
              onPressed: _cancelFingerprintScan,
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );

    print('[Fingerprint] Starting Firestore listener');
    final timestamp = DateTime.now();
    print('[Fingerprint] Reference timestamp: ${timestamp.toIso8601String()}');
    
    _fingerprintSubscription = FirebaseFirestore.instance
        .collection('fingerprints')
        .orderBy('timestamp', descending: true)
        .limit(1)
        .snapshots()
        .listen((snapshot) {
          if (snapshot.docs.isNotEmpty) {
            final doc = snapshot.docs.first;
            final data = doc.data();
            print('[Fingerprint] Received document: ${doc.id}');
            
            if (data['timestamp'] != null) {
              final fingerprintTimestamp = (data['timestamp'] as Timestamp).toDate();
              print('[Fingerprint] Document timestamp: ${fingerprintTimestamp.toIso8601String()}');
              
              if (fingerprintTimestamp.isAfter(timestamp)) {
                print('[Fingerprint] New fingerprint detected!');
                _fingerprintSubscription?.cancel();
                _timeoutTimer?.cancel();
                
                print('[Fingerprint] Fingerprint base64: ${data}');
                widget.onChanged('fingerprintData', data['fingerprint_sample']);
                widget.onChanged('fingerprintTimestamp', fingerprintTimestamp.toIso8601String());
                
                print('[Fingerprint] Capture successful');
                Navigator.pop(context);
                setState(() {
                  _isScanning = false;
                  _errorMessage = null;
                });
              } else {
                print('[Fingerprint] Old document, continuing to wait...');
              }
            } else {
              print('[Fingerprint] Warning: Document missing timestamp field');
            }
          } else {
            print('[Fingerprint] No documents found in snapshot');
          }
        }, onError: (error) {
          print('[Fingerprint] Error in Firestore listener: $error');
          _timeoutTimer?.cancel();
          setState(() {
            _errorMessage = 'Scanner not reachable';
            _isScanning = false;
          });
          Navigator.pop(context);
        });

    print('[Fingerprint] Starting timeout countdown');
    await Future.delayed(timeoutDuration);
    if (_isScanning) {
      print('[Fingerprint] Scan timed out after ${timeoutDuration.inSeconds} seconds');
      _fingerprintSubscription?.cancel();
      _timeoutTimer?.cancel();
      Navigator.pop(context);
      setState(() {
        _isScanning = false;
        _errorMessage = 'Timed out. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final captured = widget.formData['fingerprintData'] != null;
    final good = ZToneColors.of(context, ZTone.good);
    final bad = ZToneColors.of(context, ZTone.bad);

    final Color ring = _isScanning
        ? s.primary
        : captured
            ? good.fg
            : s.outlineVariant;
    final Color iconBg = _isScanning
        ? s.primaryContainer
        : captured
            ? good.bg
            : s.surfaceContainer;
    final Color iconFg = _isScanning
        ? s.primary
        : captured
            ? good.fg
            : s.onSurfaceVariant;

    return Column(
      children: [
        const SizedBox(height: 4),
        if (_errorMessage != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: bad.bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, color: bad.fg, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(color: bad.fg, fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        Center(
          child: Material(
            color: s.surface,
            shape: CircleBorder(side: BorderSide(color: ring, width: 2)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _isScanning ? null : () {
                print('[Fingerprint] Fingerprint scan button clicked');
                _startFingerprintScan();
              },
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 184,
                height: 184,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
                      child: Icon(
                        captured && !_isScanning
                            ? Icons.verified_rounded
                            : Icons.fingerprint,
                        size: 44,
                        color: iconFg,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        _isScanning
                          ? 'Scanning…'
                          : captured
                            ? 'Captured'
                            : 'Tap to scan',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _isScanning
                            ? s.primary
                            : captured
                              ? good.fg
                              : s.onSurface,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (captured)
          OutlinedButton.icon(
            onPressed: _isScanning ? null : () {
              print('[Fingerprint] Scan Again button clicked');
              _startFingerprintScan();
            },
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Rescan'),
          ),
      ],
    );
  }
}
