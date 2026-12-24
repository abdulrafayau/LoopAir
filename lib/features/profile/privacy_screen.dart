import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';

/// In-app privacy policy. Google Play also needs this text hosted at a public
/// URL in the Play Console listing.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static final _sections = [
    ('What we collect',
        'Your name, university email, registration number and programme. When you check in or leave an '
            'event, the time and your device location at that moment. Feedback you choose to give, lost & '
            'found posts, and society memberships.'),
    ('When location is used',
        'Only at the moment you tap Check in, scan a check-in QR, mark yourself present or tap Leave. '
            'LoopAir does not track your location in the background.'),
    ('Why',
        'To prove attendance at university events and society meetings, so it can count toward class '
            'attendance, and to flag records that look wrong (for example a check-in far from the venue).'),
    ('Who can see it',
        'You. The organising society and its faculty focal person, for their own events only. The '
            'administrator, for resolving disputes. Instructors who enter your slip code see that one slip.'),
    ('Camera and notifications',
        'The camera only reads QR codes. No photo is taken or saved. Event reminders are optional and are '
            'scheduled on your phone; nothing is sent to us.'),
    ('Where it is kept',
        'In a cloud database run by Supabase, with access rules for every role. A copy of what you can see '
            'is kept on your phone so the app works offline, and is removed when you sign out. LoopAir has no '
            'ads or tracking, and your data is not sold.'),
    ('Security',
        'Everything is sent over an encrypted connection. Passwords are stored only as one-way hashes, so '
            'nobody can read them. Repeated failed sign-ins are locked for a while.'),
    ('Your choices',
        'You can deny location permission. Your check-in is still saved but flagged for manual review. '
            'You can delete your account at any time from Profile, which permanently removes your data.'),
    ('Contact', 'Office of Student Affairs, Air University, E-9, Islamabad.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Headline('Privacy\n', 'policy', size: 28),
        const SizedBox(height: 6),
        Text('Last updated December 2026', style: AppText.small),
        const SizedBox(height: 20),
        for (final s in _sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.$1, style: AppText.heading),
                const SizedBox(height: 6),
                Text(s.$2, style: AppText.body),
              ]),
            ),
          ),
      ]),
    );
  }
}
