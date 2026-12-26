import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/assets.dart';

/// An airport, or a city's group of airports.
class AirportInfo {
  const AirportInfo({required this.code, required this.city, required this.name, required this.country});

  final String code;
  final String city;
  final String name;

  /// An ISO 3166 alpha-2 code, like `IS`.
  final String country;

  /// [country], or null when it isn't known.
  String? get countryCode => country.length == 2 ? country : null;

  @override
  bool operator ==(Object other) =>
      other is AirportInfo && other.code == code && other.city == city && other.name == name && other.country == country;

  @override
  int get hashCode => Object.hash(code, city, name, country);

  @override
  String toString() => 'AirportInfo($code, $city, $name, $country)';
}

/// The airports travellers use most, named the way they know them, and the
/// codes that stand for all of a city's airports. The rest are in
/// `assets/airports.txt`.
const _airports = {
  // City/metropolitan IATA codes
  'NYC': AirportInfo(code: 'NYC', city: 'New York', name: 'All New York Airports', country: 'US'),
  'LON': AirportInfo(code: 'LON', city: 'London', name: 'All London Airports', country: 'GB'),
  'PAR': AirportInfo(code: 'PAR', city: 'Paris', name: 'All Paris Airports', country: 'FR'),
  'ROM': AirportInfo(code: 'ROM', city: 'Rome', name: 'All Rome Airports', country: 'IT'),
  'MIL': AirportInfo(code: 'MIL', city: 'Milan', name: 'All Milan Airports', country: 'IT'),
  'TYO': AirportInfo(code: 'TYO', city: 'Tokyo', name: 'All Tokyo Airports', country: 'JP'),
  'SEL': AirportInfo(code: 'SEL', city: 'Seoul', name: 'All Seoul Airports', country: 'KR'),
  'BUE': AirportInfo(code: 'BUE', city: 'Buenos Aires', name: 'All Buenos Aires Airports', country: 'AR'),
  'RIO': AirportInfo(code: 'RIO', city: 'Rio de Janeiro', name: 'All Rio Airports', country: 'BR'),

  // United States
  'JFK': AirportInfo(code: 'JFK', city: 'New York', name: 'John F. Kennedy Intl', country: 'US'),
  'LGA': AirportInfo(code: 'LGA', city: 'New York', name: 'LaGuardia', country: 'US'),
  'EWR': AirportInfo(code: 'EWR', city: 'Newark', name: 'Newark Liberty Intl', country: 'US'),
  'LAX': AirportInfo(code: 'LAX', city: 'Los Angeles', name: 'Los Angeles Intl', country: 'US'),
  'SFO': AirportInfo(code: 'SFO', city: 'San Francisco', name: 'San Francisco Intl', country: 'US'),
  'SAN': AirportInfo(code: 'SAN', city: 'San Diego', name: 'San Diego Intl', country: 'US'),
  'SJC': AirportInfo(code: 'SJC', city: 'San Jose', name: 'San Jose Mineta Intl', country: 'US'),
  'OAK': AirportInfo(code: 'OAK', city: 'Oakland', name: 'Oakland Intl', country: 'US'),
  'ORD': AirportInfo(code: 'ORD', city: 'Chicago', name: "O'Hare Intl", country: 'US'),
  'MDW': AirportInfo(code: 'MDW', city: 'Chicago', name: 'Midway Intl', country: 'US'),
  'MIA': AirportInfo(code: 'MIA', city: 'Miami', name: 'Miami Intl', country: 'US'),
  'FLL': AirportInfo(code: 'FLL', city: 'Fort Lauderdale', name: 'Fort Lauderdale-Hollywood Intl', country: 'US'),
  'MCO': AirportInfo(code: 'MCO', city: 'Orlando', name: 'Orlando Intl', country: 'US'),
  'TPA': AirportInfo(code: 'TPA', city: 'Tampa', name: 'Tampa Intl', country: 'US'),
  'ATL': AirportInfo(code: 'ATL', city: 'Atlanta', name: 'Hartsfield-Jackson Atlanta Intl', country: 'US'),
  'BOS': AirportInfo(code: 'BOS', city: 'Boston', name: 'Logan Intl', country: 'US'),
  'PHL': AirportInfo(code: 'PHL', city: 'Philadelphia', name: 'Philadelphia Intl', country: 'US'),
  'CLT': AirportInfo(code: 'CLT', city: 'Charlotte', name: 'Charlotte Douglas Intl', country: 'US'),
  'RDU': AirportInfo(code: 'RDU', city: 'Raleigh-Durham', name: 'Raleigh-Durham Intl', country: 'US'),
  'SEA': AirportInfo(code: 'SEA', city: 'Seattle', name: 'Seattle-Tacoma Intl', country: 'US'),
  'PDX': AirportInfo(code: 'PDX', city: 'Portland', name: 'Portland Intl', country: 'US'),
  'LAS': AirportInfo(code: 'LAS', city: 'Las Vegas', name: 'Harry Reid Intl', country: 'US'),
  'PHX': AirportInfo(code: 'PHX', city: 'Phoenix', name: 'Phoenix Sky Harbor Intl', country: 'US'),
  'DEN': AirportInfo(code: 'DEN', city: 'Denver', name: 'Denver Intl', country: 'US'),
  'DFW': AirportInfo(code: 'DFW', city: 'Dallas', name: 'Dallas/Fort Worth Intl', country: 'US'),
  'DAL': AirportInfo(code: 'DAL', city: 'Dallas', name: 'Dallas Love Field', country: 'US'),
  'IAH': AirportInfo(code: 'IAH', city: 'Houston', name: 'George Bush Intercontinental', country: 'US'),
  'HOU': AirportInfo(code: 'HOU', city: 'Houston', name: 'William P. Hobby', country: 'US'),
  'BNA': AirportInfo(code: 'BNA', city: 'Nashville', name: 'Nashville Intl', country: 'US'),
  'MSP': AirportInfo(code: 'MSP', city: 'Minneapolis', name: 'Minneapolis-Saint Paul Intl', country: 'US'),
  'DTW': AirportInfo(code: 'DTW', city: 'Detroit', name: 'Detroit Metro', country: 'US'),
  'SLC': AirportInfo(code: 'SLC', city: 'Salt Lake City', name: 'Salt Lake City Intl', country: 'US'),
  'ANC': AirportInfo(code: 'ANC', city: 'Anchorage', name: 'Ted Stevens Anchorage Intl', country: 'US'),
  'IAD': AirportInfo(code: 'IAD', city: 'Washington', name: 'Dulles Intl', country: 'US'),
  'DCA': AirportInfo(code: 'DCA', city: 'Washington', name: 'Reagan National', country: 'US'),

  // Canada
  'YYZ': AirportInfo(code: 'YYZ', city: 'Toronto', name: 'Toronto Pearson', country: 'CA'),
  'YTZ': AirportInfo(code: 'YTZ', city: 'Toronto', name: 'Billy Bishop Toronto City', country: 'CA'),
  'YVR': AirportInfo(code: 'YVR', city: 'Vancouver', name: 'Vancouver Intl', country: 'CA'),
  'YUL': AirportInfo(code: 'YUL', city: 'Montreal', name: 'Montreal-Trudeau', country: 'CA'),
  'YOW': AirportInfo(code: 'YOW', city: 'Ottawa', name: 'Ottawa Macdonald-Cartier Intl', country: 'CA'),
  'YYC': AirportInfo(code: 'YYC', city: 'Calgary', name: 'Calgary Intl', country: 'CA'),
  'YEG': AirportInfo(code: 'YEG', city: 'Edmonton', name: 'Edmonton Intl', country: 'CA'),

  // UK & Ireland
  'LHR': AirportInfo(code: 'LHR', city: 'London', name: 'Heathrow', country: 'GB'),
  'LGW': AirportInfo(code: 'LGW', city: 'London', name: 'Gatwick', country: 'GB'),
  'STN': AirportInfo(code: 'STN', city: 'London', name: 'Stansted', country: 'GB'),
  'LTN': AirportInfo(code: 'LTN', city: 'London', name: 'Luton', country: 'GB'),
  'LCY': AirportInfo(code: 'LCY', city: 'London', name: 'London City', country: 'GB'),
  'MAN': AirportInfo(code: 'MAN', city: 'Manchester', name: 'Manchester', country: 'GB'),
  'BHX': AirportInfo(code: 'BHX', city: 'Birmingham', name: 'Birmingham', country: 'GB'),
  'EDI': AirportInfo(code: 'EDI', city: 'Edinburgh', name: 'Edinburgh', country: 'GB'),
  'GLA': AirportInfo(code: 'GLA', city: 'Glasgow', name: 'Glasgow', country: 'GB'),
  'DUB': AirportInfo(code: 'DUB', city: 'Dublin', name: 'Dublin', country: 'IE'),

  // Western/Central Europe
  'CDG': AirportInfo(code: 'CDG', city: 'Paris', name: 'Charles de Gaulle', country: 'FR'),
  'ORY': AirportInfo(code: 'ORY', city: 'Paris', name: 'Orly', country: 'FR'),
  'NCE': AirportInfo(code: 'NCE', city: 'Nice', name: "Nice Cote d'Azur", country: 'FR'),
  'LYS': AirportInfo(code: 'LYS', city: 'Lyon', name: 'Lyon-Saint Exupery', country: 'FR'),
  'AMS': AirportInfo(code: 'AMS', city: 'Amsterdam', name: 'Schiphol', country: 'NL'),
  'BRU': AirportInfo(code: 'BRU', city: 'Brussels', name: 'Brussels', country: 'BE'),
  'ZRH': AirportInfo(code: 'ZRH', city: 'Zurich', name: 'Zurich', country: 'CH'),
  'GVA': AirportInfo(code: 'GVA', city: 'Geneva', name: 'Geneva', country: 'CH'),
  'FRA': AirportInfo(code: 'FRA', city: 'Frankfurt', name: 'Frankfurt Main', country: 'DE'),
  'MUC': AirportInfo(code: 'MUC', city: 'Munich', name: 'Munich', country: 'DE'),
  'BER': AirportInfo(code: 'BER', city: 'Berlin', name: 'Berlin Brandenburg', country: 'DE'),
  'DUS': AirportInfo(code: 'DUS', city: 'Dusseldorf', name: 'Dusseldorf', country: 'DE'),
  'HAM': AirportInfo(code: 'HAM', city: 'Hamburg', name: 'Hamburg', country: 'DE'),
  'VIE': AirportInfo(code: 'VIE', city: 'Vienna', name: 'Vienna', country: 'AT'),
  'PRG': AirportInfo(code: 'PRG', city: 'Prague', name: 'Vaclav Havel Prague', country: 'CZ'),
  'WAW': AirportInfo(code: 'WAW', city: 'Warsaw', name: 'Chopin', country: 'PL'),

  // Southern Europe
  'MAD': AirportInfo(code: 'MAD', city: 'Madrid', name: 'Adolfo Suarez Madrid-Barajas', country: 'ES'),
  'BCN': AirportInfo(code: 'BCN', city: 'Barcelona', name: 'Barcelona El Prat', country: 'ES'),
  'PMI': AirportInfo(code: 'PMI', city: 'Palma de Mallorca', name: 'Palma de Mallorca', country: 'ES'),
  'AGP': AirportInfo(code: 'AGP', city: 'Malaga', name: 'Malaga-Costa del Sol', country: 'ES'),
  'LIS': AirportInfo(code: 'LIS', city: 'Lisbon', name: 'Humberto Delgado', country: 'PT'),
  'OPO': AirportInfo(code: 'OPO', city: 'Porto', name: 'Francisco Sa Carneiro', country: 'PT'),
  'FCO': AirportInfo(code: 'FCO', city: 'Rome', name: 'Leonardo da Vinci Fiumicino', country: 'IT'),
  'CIA': AirportInfo(code: 'CIA', city: 'Rome', name: 'Ciampino', country: 'IT'),
  'MXP': AirportInfo(code: 'MXP', city: 'Milan', name: 'Malpensa', country: 'IT'),
  'LIN': AirportInfo(code: 'LIN', city: 'Milan', name: 'Linate', country: 'IT'),
  'VCE': AirportInfo(code: 'VCE', city: 'Venice', name: 'Marco Polo', country: 'IT'),
  'NAP': AirportInfo(code: 'NAP', city: 'Naples', name: 'Naples Intl', country: 'IT'),
  'ATH': AirportInfo(code: 'ATH', city: 'Athens', name: 'Athens Intl', country: 'GR'),

  // Nordics
  'CPH': AirportInfo(code: 'CPH', city: 'Copenhagen', name: 'Copenhagen', country: 'DK'),
  'ARN': AirportInfo(code: 'ARN', city: 'Stockholm', name: 'Arlanda', country: 'SE'),
  'OSL': AirportInfo(code: 'OSL', city: 'Oslo', name: 'Oslo Gardermoen', country: 'NO'),
  'HEL': AirportInfo(code: 'HEL', city: 'Helsinki', name: 'Helsinki', country: 'FI'),
  'KEF': AirportInfo(code: 'KEF', city: 'Reykjavik', name: 'Keflavik', country: 'IS'),

  // Eastern Europe/Balkans/Turkey
  'IST': AirportInfo(code: 'IST', city: 'Istanbul', name: 'Istanbul', country: 'TR'),
  'SAW': AirportInfo(code: 'SAW', city: 'Istanbul', name: 'Sabiha Gokcen', country: 'TR'),
  'OTP': AirportInfo(code: 'OTP', city: 'Bucharest', name: 'Henri Coanda', country: 'RO'),
  'SOF': AirportInfo(code: 'SOF', city: 'Sofia', name: 'Sofia', country: 'BG'),
  'BEG': AirportInfo(code: 'BEG', city: 'Belgrade', name: 'Nikola Tesla', country: 'RS'),
  'ZAG': AirportInfo(code: 'ZAG', city: 'Zagreb', name: 'Franjo Tudman', country: 'HR'),

  // Middle East
  'DXB': AirportInfo(code: 'DXB', city: 'Dubai', name: 'Dubai Intl', country: 'AE'),
  'DWC': AirportInfo(code: 'DWC', city: 'Dubai', name: 'Al Maktoum Intl', country: 'AE'),
  'AUH': AirportInfo(code: 'AUH', city: 'Abu Dhabi', name: 'Zayed Intl', country: 'AE'),
  'DOH': AirportInfo(code: 'DOH', city: 'Doha', name: 'Hamad Intl', country: 'QA'),
  'RUH': AirportInfo(code: 'RUH', city: 'Riyadh', name: 'King Khalid Intl', country: 'SA'),
  'JED': AirportInfo(code: 'JED', city: 'Jeddah', name: 'King Abdulaziz Intl', country: 'SA'),
  'TLV': AirportInfo(code: 'TLV', city: 'Tel Aviv', name: 'Ben Gurion', country: 'IL'),
  'AMM': AirportInfo(code: 'AMM', city: 'Amman', name: 'Queen Alia Intl', country: 'JO'),
  'BAH': AirportInfo(code: 'BAH', city: 'Manama', name: 'Bahrain Intl', country: 'BH'),
  'MCT': AirportInfo(code: 'MCT', city: 'Muscat', name: 'Muscat Intl', country: 'OM'),
  'KWI': AirportInfo(code: 'KWI', city: 'Kuwait City', name: 'Kuwait Intl', country: 'KW'),

  // South Asia
  'DEL': AirportInfo(code: 'DEL', city: 'Delhi', name: 'Indira Gandhi Intl', country: 'IN'),
  'BOM': AirportInfo(code: 'BOM', city: 'Mumbai', name: 'Chhatrapati Shivaji Maharaj Intl', country: 'IN'),
  'BLR': AirportInfo(code: 'BLR', city: 'Bengaluru', name: 'Kempegowda Intl', country: 'IN'),
  'HYD': AirportInfo(code: 'HYD', city: 'Hyderabad', name: 'Rajiv Gandhi Intl', country: 'IN'),
  'MAA': AirportInfo(code: 'MAA', city: 'Chennai', name: 'Chennai Intl', country: 'IN'),
  'COK': AirportInfo(code: 'COK', city: 'Kochi', name: 'Cochin Intl', country: 'IN'),
  'CCU': AirportInfo(code: 'CCU', city: 'Kolkata', name: 'Netaji Subhas Chandra Bose Intl', country: 'IN'),
  'KTM': AirportInfo(code: 'KTM', city: 'Kathmandu', name: 'Tribhuvan Intl', country: 'NP'),
  'CMB': AirportInfo(code: 'CMB', city: 'Colombo', name: 'Bandaranaike Intl', country: 'LK'),
  'DAC': AirportInfo(code: 'DAC', city: 'Dhaka', name: 'Hazrat Shahjalal Intl', country: 'BD'),
  'KHI': AirportInfo(code: 'KHI', city: 'Karachi', name: 'Jinnah Intl', country: 'PK'),
  'ISB': AirportInfo(code: 'ISB', city: 'Islamabad', name: 'Islamabad Intl', country: 'PK'),
  'LHE': AirportInfo(code: 'LHE', city: 'Lahore', name: 'Allama Iqbal Intl', country: 'PK'),

  // Southeast & East Asia
  'SIN': AirportInfo(code: 'SIN', city: 'Singapore', name: 'Changi', country: 'SG'),
  'KUL': AirportInfo(code: 'KUL', city: 'Kuala Lumpur', name: 'Kuala Lumpur Intl', country: 'MY'),
  'PEN': AirportInfo(code: 'PEN', city: 'Penang', name: 'Penang Intl', country: 'MY'),
  'BKK': AirportInfo(code: 'BKK', city: 'Bangkok', name: 'Suvarnabhumi', country: 'TH'),
  'DMK': AirportInfo(code: 'DMK', city: 'Bangkok', name: 'Don Mueang', country: 'TH'),
  'HKT': AirportInfo(code: 'HKT', city: 'Phuket', name: 'Phuket Intl', country: 'TH'),
  'CNX': AirportInfo(code: 'CNX', city: 'Chiang Mai', name: 'Chiang Mai Intl', country: 'TH'),
  'CGK': AirportInfo(code: 'CGK', city: 'Jakarta', name: 'Soekarno-Hatta Intl', country: 'ID'),
  'DPS': AirportInfo(code: 'DPS', city: 'Denpasar', name: 'Ngurah Rai Intl', country: 'ID'),
  'MNL': AirportInfo(code: 'MNL', city: 'Manila', name: 'Ninoy Aquino Intl', country: 'PH'),
  'CEB': AirportInfo(code: 'CEB', city: 'Cebu', name: 'Mactan-Cebu Intl', country: 'PH'),
  'HAN': AirportInfo(code: 'HAN', city: 'Hanoi', name: 'Noi Bai Intl', country: 'VN'),
  'SGN': AirportInfo(code: 'SGN', city: 'Ho Chi Minh City', name: 'Tan Son Nhat Intl', country: 'VN'),
  'DAD': AirportInfo(code: 'DAD', city: 'Da Nang', name: 'Da Nang Intl', country: 'VN'),
  'HND': AirportInfo(code: 'HND', city: 'Tokyo', name: 'Haneda', country: 'JP'),
  'NRT': AirportInfo(code: 'NRT', city: 'Tokyo', name: 'Narita Intl', country: 'JP'),
  'KIX': AirportInfo(code: 'KIX', city: 'Osaka', name: 'Kansai Intl', country: 'JP'),
  'ITM': AirportInfo(code: 'ITM', city: 'Osaka', name: 'Osaka Intl', country: 'JP'),
  'NGO': AirportInfo(code: 'NGO', city: 'Nagoya', name: 'Chubu Centrair Intl', country: 'JP'),
  'FUK': AirportInfo(code: 'FUK', city: 'Fukuoka', name: 'Fukuoka', country: 'JP'),
  'CTS': AirportInfo(code: 'CTS', city: 'Sapporo', name: 'New Chitose', country: 'JP'),
  'ICN': AirportInfo(code: 'ICN', city: 'Seoul', name: 'Incheon Intl', country: 'KR'),
  'GMP': AirportInfo(code: 'GMP', city: 'Seoul', name: 'Gimpo Intl', country: 'KR'),
  'PUS': AirportInfo(code: 'PUS', city: 'Busan', name: 'Gimhae Intl', country: 'KR'),
  'HKG': AirportInfo(code: 'HKG', city: 'Hong Kong', name: 'Hong Kong Intl', country: 'HK'),
  'TPE': AirportInfo(code: 'TPE', city: 'Taipei', name: 'Taoyuan Intl', country: 'TW'),
  'TSA': AirportInfo(code: 'TSA', city: 'Taipei', name: 'Taipei Songshan', country: 'TW'),
  'PEK': AirportInfo(code: 'PEK', city: 'Beijing', name: 'Beijing Capital Intl', country: 'CN'),
  'PKX': AirportInfo(code: 'PKX', city: 'Beijing', name: 'Beijing Daxing Intl', country: 'CN'),
  'PVG': AirportInfo(code: 'PVG', city: 'Shanghai', name: 'Shanghai Pudong Intl', country: 'CN'),
  'SHA': AirportInfo(code: 'SHA', city: 'Shanghai', name: 'Shanghai Hongqiao Intl', country: 'CN'),
  'CAN': AirportInfo(code: 'CAN', city: 'Guangzhou', name: 'Baiyun Intl', country: 'CN'),
  'SZX': AirportInfo(code: 'SZX', city: 'Shenzhen', name: "Shenzhen Bao'an Intl", country: 'CN'),
  'XIY': AirportInfo(code: 'XIY', city: "Xi'an", name: 'Xianyang Intl', country: 'CN'),
  'CTU': AirportInfo(code: 'CTU', city: 'Chengdu', name: 'Shuangliu Intl', country: 'CN'),

  // Oceania
  'SYD': AirportInfo(code: 'SYD', city: 'Sydney', name: 'Kingsford Smith', country: 'AU'),
  'MEL': AirportInfo(code: 'MEL', city: 'Melbourne', name: 'Melbourne', country: 'AU'),
  'BNE': AirportInfo(code: 'BNE', city: 'Brisbane', name: 'Brisbane', country: 'AU'),
  'PER': AirportInfo(code: 'PER', city: 'Perth', name: 'Perth', country: 'AU'),
  'ADL': AirportInfo(code: 'ADL', city: 'Adelaide', name: 'Adelaide', country: 'AU'),
  'OOL': AirportInfo(code: 'OOL', city: 'Gold Coast', name: 'Gold Coast', country: 'AU'),
  'AKL': AirportInfo(code: 'AKL', city: 'Auckland', name: 'Auckland', country: 'NZ'),
  'CHC': AirportInfo(code: 'CHC', city: 'Christchurch', name: 'Christchurch', country: 'NZ'),
  'WLG': AirportInfo(code: 'WLG', city: 'Wellington', name: 'Wellington', country: 'NZ'),

  // Latin America
  'GRU': AirportInfo(code: 'GRU', city: 'Sao Paulo', name: 'Guarulhos Intl', country: 'BR'),
  'CGH': AirportInfo(code: 'CGH', city: 'Sao Paulo', name: 'Congonhas', country: 'BR'),
  'GIG': AirportInfo(code: 'GIG', city: 'Rio de Janeiro', name: 'Galeao Intl', country: 'BR'),
  'SDU': AirportInfo(code: 'SDU', city: 'Rio de Janeiro', name: 'Santos Dumont', country: 'BR'),
  'BSB': AirportInfo(code: 'BSB', city: 'Brasilia', name: 'Brasilia Intl', country: 'BR'),
  'CNF': AirportInfo(code: 'CNF', city: 'Belo Horizonte', name: 'Tancredo Neves Intl', country: 'BR'),
  'MEX': AirportInfo(code: 'MEX', city: 'Mexico City', name: 'Benito Juarez Intl', country: 'MX'),
  'NLU': AirportInfo(code: 'NLU', city: 'Mexico City', name: 'Felipe Angeles Intl', country: 'MX'),
  'CUN': AirportInfo(code: 'CUN', city: 'Cancun', name: 'Cancun Intl', country: 'MX'),
  'GDL': AirportInfo(code: 'GDL', city: 'Guadalajara', name: 'Guadalajara Intl', country: 'MX'),
  'SJD': AirportInfo(code: 'SJD', city: 'San Jose del Cabo', name: 'Los Cabos Intl', country: 'MX'),
  'PTY': AirportInfo(code: 'PTY', city: 'Panama City', name: 'Tocumen Intl', country: 'PA'),
  'BOG': AirportInfo(code: 'BOG', city: 'Bogota', name: 'El Dorado Intl', country: 'CO'),
  'LIM': AirportInfo(code: 'LIM', city: 'Lima', name: 'Jorge Chavez Intl', country: 'PE'),
  'SCL': AirportInfo(code: 'SCL', city: 'Santiago', name: 'Arturo Merino Benitez Intl', country: 'CL'),
  'EZE': AirportInfo(code: 'EZE', city: 'Buenos Aires', name: 'Ministro Pistarini Intl', country: 'AR'),
  'AEP': AirportInfo(code: 'AEP', city: 'Buenos Aires', name: 'Jorge Newbery', country: 'AR'),

  // Africa
  'CPT': AirportInfo(code: 'CPT', city: 'Cape Town', name: 'Cape Town Intl', country: 'ZA'),
  'JNB': AirportInfo(code: 'JNB', city: 'Johannesburg', name: 'O. R. Tambo Intl', country: 'ZA'),
  'DUR': AirportInfo(code: 'DUR', city: 'Durban', name: 'King Shaka Intl', country: 'ZA'),
  'CAI': AirportInfo(code: 'CAI', city: 'Cairo', name: 'Cairo Intl', country: 'EG'),
  'HRG': AirportInfo(code: 'HRG', city: 'Hurghada', name: 'Hurghada Intl', country: 'EG'),
  'RAK': AirportInfo(code: 'RAK', city: 'Marrakech', name: 'Menara', country: 'MA'),
  'CMN': AirportInfo(code: 'CMN', city: 'Casablanca', name: 'Mohammed V Intl', country: 'MA'),
  'TUN': AirportInfo(code: 'TUN', city: 'Tunis', name: 'Tunis-Carthage Intl', country: 'TN'),
  'ADD': AirportInfo(code: 'ADD', city: 'Addis Ababa', name: 'Bole Intl', country: 'ET'),
  'NBO': AirportInfo(code: 'NBO', city: 'Nairobi', name: 'Jomo Kenyatta Intl', country: 'KE'),
  'LOS': AirportInfo(code: 'LOS', city: 'Lagos', name: 'Murtala Muhammed Intl', country: 'NG'),
  'ACC': AirportInfo(code: 'ACC', city: 'Accra', name: 'Kotoka Intl', country: 'GH'),
};

AirportInfo? resolveAirportCode(String code) {
  final normalized = code.trim().toUpperCase();
  if (normalized.isEmpty) return null;
  return _airports[normalized];
}

String formatAirportShort(String code) {
  final normalized = code.trim().toUpperCase();
  if (normalized.isEmpty) return '';
  final resolved = resolveAirportCode(normalized);
  return resolved != null ? '$normalized - ${resolved.city}' : normalized;
}

/// A place on Earth, in degrees.
typedef LatLon = ({double lat, double lon});

/// Every airport with flights, as `tool/airports.py` wrote it from
/// OurAirports' public-domain data: one per line, `code|country|lat|lon|city|name`.
class AirportTable {
  AirportTable.parse(String text) {
    for (final line in const LineSplitter().convert(text)) {
      if (line.length > 4 && line[3] == '|') _lines[line.substring(0, 3)] = line;
    }
  }

  final _lines = <String, String>{};

  int get length => _lines.length;
  Iterable<String> get codes => _lines.keys;

  List<String>? _row(String code) => _lines[code.trim().toUpperCase()]?.split('|');

  /// The airport for [code], by its built-in name if it has one.
  AirportInfo? operator [](String code) =>
      resolveAirportCode(code) ??
      switch (_row(code)) {
        [final code, final country, _, _, final city, final name] => AirportInfo(code: code, city: city, name: name, country: country),
        _ => null,
      };

  /// Where the airport is; null for a city's code, which is no one place.
  LatLon? position(String code) => switch (_row(code)) {
    [_, _, final lat, final lon, _, _] => (lat: double.parse(lat), lon: double.parse(lon)),
    _ => null,
  };
}

/// The airport table shipped with the app, read once when first needed.
final airportTableProvider = FutureProvider<AirportTable>((ref) async => AirportTable.parse(await readAsset('assets/airports.txt')));

/// The airport for a code; null for an empty or unknown one.
final airportInfoProvider = FutureProvider.autoDispose.family<AirportInfo?, String>((ref, code) async {
  // Known without waiting for the table.
  final known = resolveAirportCode(code);
  return known ?? (await ref.watch(airportTableProvider.future))[code];
});
