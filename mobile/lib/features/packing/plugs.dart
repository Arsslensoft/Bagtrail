/// The sockets of each country, by their IEC letter. A country is left out
/// when its sockets vary too much to say.
const _sockets = {
  'AD': 'CF', 'AE': 'G', 'AF': 'CF', 'AG': 'AB', 'AL': 'CF', 'AM': 'CF', 'AO': 'CF', 'AR': 'CI', 'AT': 'CF', 'AU': 'I', //
  'AW': 'ABF', 'AZ': 'CF', 'BA': 'CF', 'BB': 'AB', 'BE': 'CE', 'BF': 'CE', 'BG': 'CF', 'BH': 'G', 'BI': 'CE', 'BJ': 'CE',
  'BM': 'AB', 'BN': 'G', 'BR': 'CN', 'BS': 'AB', 'BW': 'DG', 'BY': 'CF', 'BZ': 'ABG', 'CA': 'AB', 'CF': 'CE', 'CG': 'CE',
  'CH': 'CJ', 'CI': 'CE', 'CK': 'I', 'CL': 'CL', 'CM': 'CE', 'CN': 'ACI', 'CO': 'AB', 'CR': 'AB', 'CV': 'CF', 'CY': 'G',
  'CZ': 'CE', 'DE': 'CF', 'DJ': 'CE', 'DK': 'CEFK', 'DM': 'DG', 'DO': 'AB', 'DZ': 'CF', 'EC': 'AB', 'EE': 'CF', 'EG': 'CF',
  'ES': 'CF', 'ET': 'CF', 'FI': 'CF', 'FJ': 'I', 'FO': 'CEFK', 'FR': 'CE', 'GB': 'G', 'GD': 'G', 'GE': 'CF', 'GG': 'G',
  'GH': 'DG', 'GI': 'CG', 'GL': 'CEFK', 'GM': 'G', 'GP': 'CE', 'GR': 'CF', 'GT': 'AB', 'GU': 'AB', 'HK': 'G', 'HN': 'AB',
  'HR': 'CF', 'HT': 'AB', 'HU': 'CF', 'ID': 'CF', 'IE': 'G', 'IL': 'CH', 'IM': 'G', 'IN': 'CDM', 'IQ': 'CDG', 'IR': 'CF',
  'IS': 'CF', 'IT': 'CFL', 'JE': 'G', 'JM': 'AB', 'JO': 'CDFGJ', 'JP': 'AB', 'KE': 'G', 'KG': 'CF', 'KH': 'ACG', 'KI': 'I',
  'KM': 'CE', 'KR': 'CF', 'KW': 'G', 'KY': 'AB', 'KZ': 'CF', 'LC': 'G', 'LI': 'CJ', 'LK': 'DG', 'LS': 'M', 'LT': 'CF',
  'LU': 'CF', 'LV': 'CF', 'MA': 'CE', 'MC': 'CEF', 'MD': 'CF', 'ME': 'CF', 'MG': 'CE', 'MH': 'AB', 'MK': 'CF', 'ML': 'CE',
  'MN': 'CE', 'MO': 'G', 'MP': 'AB', 'MQ': 'CE', 'MT': 'G', 'MU': 'CG', 'MV': 'DG', 'MW': 'G', 'MX': 'AB', 'MY': 'G',
  'MZ': 'CFM', 'NA': 'DM', 'NC': 'CF', 'NG': 'DG', 'NI': 'AB', 'NL': 'CF', 'NO': 'CF', 'NP': 'CDM', 'NZ': 'I', 'OM': 'G',
  'PA': 'AB', 'PE': 'ABC', 'PF': 'CE', 'PG': 'I', 'PH': 'ABC', 'PK': 'CD', 'PL': 'CE', 'PR': 'AB', 'PS': 'CH', 'PT': 'CF',
  'PW': 'AB', 'PY': 'C', 'QA': 'G', 'RE': 'CE', 'RO': 'CF', 'RS': 'CF', 'RU': 'CF', 'RW': 'CJ', 'SA': 'G', 'SC': 'G',
  'SE': 'CF', 'SG': 'G', 'SI': 'CF', 'SK': 'CE', 'SL': 'DG', 'SM': 'CFL', 'SN': 'CE', 'ST': 'CF', 'SV': 'AB', 'SZ': 'M',
  'TC': 'AB', 'TG': 'CE', 'TH': 'ABCO', 'TJ': 'CF', 'TM': 'CF', 'TN': 'CE', 'TO': 'I', 'TR': 'CF', 'TT': 'AB', 'TW': 'AB',
  'TZ': 'DG', 'UA': 'CF', 'UG': 'G', 'US': 'AB', 'UY': 'CFL', 'UZ': 'CF', 'VA': 'CFL', 'VE': 'AB', 'VG': 'AB', 'VI': 'AB',
  'VN': 'ABC', 'WS': 'I', 'XK': 'CF', 'YT': 'CE', 'ZA': 'CDMN', 'ZM': 'CDG', 'ZW': 'DG',
};

/// The sockets each plug goes into, besides its own kind.
const _alsoFits = {'A': 'B', 'C': 'EFHJKLN', 'E': 'F', 'F': 'E'};

/// What to say about the sockets in country [to] for someone from [from].
class PlugAdvice {
  const PlugAdvice({required this.needsAdapter, required this.types});

  /// Null when either country's sockets aren't known.
  final bool? needsAdapter;

  /// "type G", "types C and F"; empty when not known.
  final String types;
}

/// Whether plugs from country [from] need an adapter in [to], both ISO codes.
PlugAdvice plugAdvice({String? from, String? to}) {
  final there = _sockets[to?.toUpperCase()];
  if (there == null) return const PlugAdvice(needsAdapter: null, types: '');
  final home = _sockets[from?.toUpperCase()];
  final letters = there.split('');
  final types = letters.length == 1 ? 'type $there' : 'types ${letters.sublist(0, letters.length - 1).join(', ')} and ${letters.last}';
  bool fits(String plug) => there.contains(plug) || (_alsoFits[plug] ?? '').split('').any((s) => s.isNotEmpty && there.contains(s));
  return PlugAdvice(needsAdapter: home == null ? null : !home.split('').every(fits), types: types);
}
