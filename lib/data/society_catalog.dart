/// The clubs and societies on the Directorate of Student Affairs list for the
/// 2026 executive elections. Administrators add them with one tap.
class CatalogSociety {
  final String name, shortName, category, campus;

  /// Other names the same society may already have in the app.
  final List<String> aliases;
  const CatalogSociety(this.name, this.shortName, this.category, this.campus, [this.aliases = const []]);

  String get description => 'Official Air University club or society. Campus: $campus.';

  static String _key(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  /// Whether a society with this name or short name is this one.
  bool matches(String otherName, String otherShort) {
    final mine = {_key(name), _key(shortName), for (final a in aliases) _key(a)};
    return mine.contains(_key(otherName)) || mine.contains(_key(otherShort));
  }
}

const _main = 'Main Campus / FMC', _h11 = 'H-11 Campus', _both = 'Main and H-11';

const societyCatalog = <CatalogSociety>[
  // ---- Main Campus / FMC
  CatalogSociety('AU Fazaia Surgical Society', 'Surgical', 'Science', _main),
  CatalogSociety('AU FMC Chapter - SYNCH (Solidarity Among Young Nation for Change)', 'SYNCH',
      'Community Service', _main),
  CatalogSociety('AU Statistics and Data Analytical Sciences Society', 'Statistics', 'Science', _main),
  CatalogSociety('AIR Astronomical Society', 'Astronomy', 'Science', _main),
  CatalogSociety('AU Mathematics Society', 'Mathematics', 'Science', _main),
  CatalogSociety('AU Robotics And Automation Society', 'Robotics', 'Technology', _main),
  CatalogSociety('AU Chapter IEEE', 'IEEE', 'Technology', _main),
  CatalogSociety('AU HVACR Society', 'HVACR', 'Technology', _main),
  CatalogSociety('AU Chapter ASME', 'ASME', 'Technology', _main),
  CatalogSociety('AU Medical Engineering Design Society', 'MEDS', 'Technology', _main),
  CatalogSociety('AU Creative Hub', 'Creative Hub', 'Arts & Media', _main),
  CatalogSociety('AU Women in Computing', 'WIC', 'Technology', _main),
  CatalogSociety('AU Cyber Security Society', 'Cyber', 'Technology', _main),
  CatalogSociety('AUCIS (Computing and Innovation Society)', 'AUCIS', 'Technology', _main),
  CatalogSociety('AU E-Games Society', 'E-Games', 'Sports', _main),
  CatalogSociety('AU Chapter - Microsoft Learn Student Ambassadors', 'MLSA', 'Technology', _main),
  CatalogSociety('AU Chapter - Google Developer Students Club', 'GDSC', 'Technology', _main,
      ['GDGoC AU', 'GDGoC', 'Google Developer Groups on Campus']),
  CatalogSociety('AU BITS & BYTES', 'Bits & Bytes', 'Technology', _main),
  CatalogSociety('AU Music Society (Main Campus)', 'Music Main', 'Arts & Media', _main),
  CatalogSociety('AU Media Club (Main Campus)', 'Media Main', 'Arts & Media', _main),
  CatalogSociety('AU Thespian Society', 'Thespian', 'Arts & Media', _main),
  CatalogSociety('AU Islamic Society (Main Campus)', 'Islamic Main', 'Religious & Character', _main),
  // ---- H-11
  CatalogSociety('AU Civic Engagement Society', 'Civic', 'Community Service', _h11),
  CatalogSociety('AU International Relation (IR) Society', 'IR', 'Cultural', _h11),
  CatalogSociety('AU English Literature Society', 'English Lit', 'Literary', _h11),
  CatalogSociety('AU Zafar Shakir Club of Dramatics Arts', 'Zafar Shakir', 'Arts & Media', _h11),
  CatalogSociety('AU Psychology Society', 'Psychology', 'Science', _h11),
  CatalogSociety('AU Language Spectrum Club', 'Language', 'Literary', _h11),
  CatalogSociety('AU FINS', 'FINS', 'Business', _h11),
  CatalogSociety('AU Tax Awareness Society', 'Tax', 'Business', _h11),
  CatalogSociety('AU Business Club', 'Business', 'Business', _h11),
  CatalogSociety('AU Entrepreneurial and Environmental Club', 'Entrepreneurs', 'Business', _h11),
  CatalogSociety('AU Aviation Society', 'Aviation', 'Science', _h11),
  CatalogSociety('AU Dramatic Club (AUDC)', 'AUDC', 'Arts & Media', _h11),
  CatalogSociety('AU Music Society (H-11)', 'Music H-11', 'Arts & Media', _h11),
  CatalogSociety('AU Media Club (H-11)', 'Media H-11', 'Arts & Media', _h11),
  CatalogSociety('AU Islamic Society (H-11)', 'Islamic H-11', 'Religious & Character', _h11),
  // ---- both campuses
  CatalogSociety('AU Corporate Social Responsibility Society', 'CSR', 'Community Service', _both),
  CatalogSociety('AU Cultural & Art Society', 'Cultural', 'Cultural', _both),
  CatalogSociety('AU Animal Welfare Society', 'Animal Welfare', 'Community Service', _both),
  CatalogSociety('AU Literary Society', 'Literary', 'Literary', _both),
  CatalogSociety('The Alphas', 'Alphas', 'Community Service', _both),
  CatalogSociety('AU Shaoor Society', 'Shaoor', 'Community Service', _both),
  CatalogSociety('AU Sustainable Future Club', 'Sustainable', 'Community Service', _both),
  CatalogSociety('AU Sports & Adventure Club', 'Sports', 'Sports', _both),
];
