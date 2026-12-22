import '../protocol/lamp_models.dart';

const List<LightMode> elkModes = [
  LightMode(id: 0x80, name: 'Red', category: 'Solid'),
  LightMode(id: 0x81, name: 'Blue', category: 'Solid'),
  LightMode(id: 0x82, name: 'Green', category: 'Solid'),
  LightMode(id: 0x83, name: 'Cyan', category: 'Solid'),
  LightMode(id: 0x84, name: 'Yellow', category: 'Solid'),
  LightMode(id: 0x85, name: 'Purple', category: 'Solid'),
  LightMode(id: 0x86, name: 'White', category: 'Solid'),
  LightMode(id: 0x87, name: 'Jump 3 colors', category: 'Jump'),
  LightMode(id: 0x88, name: 'Jump 7 colors', category: 'Jump'),
  LightMode(id: 0x89, name: 'Fade 3 colors', category: 'Fade'),
  LightMode(id: 0x8A, name: 'Fade 7 colors', category: 'Fade'),
  LightMode(id: 0x8B, name: 'Breath red', category: 'Breath'),
  LightMode(id: 0x8C, name: 'Breath green', category: 'Breath'),
  LightMode(id: 0x8D, name: 'Breath blue', category: 'Breath'),
  LightMode(id: 0x8E, name: 'Breath yellow', category: 'Breath'),
  LightMode(id: 0x8F, name: 'Breath cyan', category: 'Breath'),
  LightMode(id: 0x90, name: 'Breath purple', category: 'Breath'),
  LightMode(id: 0x91, name: 'Breath white', category: 'Breath'),
  LightMode(id: 0x92, name: 'Fade red-green', category: 'Fade'),
  LightMode(id: 0x93, name: 'Fade red-blue', category: 'Fade'),
  LightMode(id: 0x94, name: 'Fade green-blue', category: 'Fade'),
  LightMode(id: 0x95, name: 'Strobe 7 colors', category: 'Strobe'),
  LightMode(id: 0x96, name: 'Strobe red', category: 'Strobe'),
  LightMode(id: 0x97, name: 'Strobe green', category: 'Strobe'),
  LightMode(id: 0x98, name: 'Strobe blue', category: 'Strobe'),
  LightMode(id: 0x99, name: 'Strobe yellow', category: 'Strobe'),
  LightMode(id: 0x9A, name: 'Strobe cyan', category: 'Strobe'),
  LightMode(id: 0x9B, name: 'Strobe purple', category: 'Strobe'),
  LightMode(id: 0x9C, name: 'Strobe white', category: 'Strobe'),
];

const List<LightMode> zenggeModes = [
  LightMode(id: 0x25, name: 'Fade 7 colors', category: 'Fade'),
  LightMode(id: 0x26, name: 'Smooth red', category: 'Smooth'),
  LightMode(id: 0x27, name: 'Smooth green', category: 'Smooth'),
  LightMode(id: 0x28, name: 'Smooth blue', category: 'Smooth'),
  LightMode(id: 0x29, name: 'Smooth yellow', category: 'Smooth'),
  LightMode(id: 0x2A, name: 'Smooth cyan', category: 'Smooth'),
  LightMode(id: 0x2B, name: 'Smooth purple', category: 'Smooth'),
  LightMode(id: 0x2C, name: 'Smooth white', category: 'Smooth'),
  LightMode(id: 0x2D, name: 'Fade red-green', category: 'Fade'),
  LightMode(id: 0x2E, name: 'Fade red-blue', category: 'Fade'),
  LightMode(id: 0x2F, name: 'Fade green-blue', category: 'Fade'),
  LightMode(id: 0x30, name: 'Strobe 7 colors', category: 'Strobe'),
  LightMode(id: 0x31, name: 'Strobe red', category: 'Strobe'),
  LightMode(id: 0x32, name: 'Strobe green', category: 'Strobe'),
  LightMode(id: 0x33, name: 'Strobe blue', category: 'Strobe'),
  LightMode(id: 0x34, name: 'Strobe yellow', category: 'Strobe'),
  LightMode(id: 0x35, name: 'Strobe cyan', category: 'Strobe'),
  LightMode(id: 0x36, name: 'Strobe purple', category: 'Strobe'),
  LightMode(id: 0x37, name: 'Strobe white', category: 'Strobe'),
  LightMode(id: 0x38, name: 'Jump 7 colors', category: 'Jump'),
];

const List<LightMode> mrStarModes = [
  LightMode(id: 1, name: 'Auto cycle', category: 'Cycle'),
  LightMode(id: 2, name: 'Symphony', category: 'Cycle'),
  LightMode(id: 4, name: 'Color jump', category: 'Jump'),
  LightMode(id: 7, name: 'Strobe 7 colors', category: 'Strobe'),
  LightMode(id: 10, name: 'Fade 7 colors', category: 'Fade'),
  LightMode(id: 55, name: 'Running water', category: 'Cycle'),
  LightMode(id: 91, name: 'Running 7 colors', category: 'Cycle'),
];

const List<LightMode> lednetModes = [
  LightMode(id: 1, name: 'Game', category: 'Activity'),
  LightMode(id: 2, name: 'Party', category: 'Activity'),
  LightMode(id: 3, name: 'Trend', category: 'Activity'),
  LightMode(id: 4, name: 'Sports', category: 'Activity'),
  LightMode(id: 5, name: 'Holiday', category: 'Activity'),
  LightMode(id: 6, name: 'Dating', category: 'Activity'),
  LightMode(id: 7, name: 'Meditation', category: 'Activity'),
  LightMode(id: 8, name: 'Work', category: 'Activity'),
  LightMode(id: 9, name: 'Birthday', category: 'Activity'),
  LightMode(id: 10, name: 'Dinner', category: 'Activity'),
  LightMode(id: 11, name: 'Iceland Blue', category: 'Nature'),
  LightMode(id: 12, name: 'Glacier Express', category: 'Nature'),
  LightMode(id: 13, name: 'Firefly Night', category: 'Nature'),
  LightMode(id: 14, name: 'Green Grass', category: 'Nature'),
  LightMode(id: 15, name: 'Northern Lights', category: 'Nature'),
  LightMode(id: 16, name: 'Dream Meteor', category: 'Sky'),
  LightMode(id: 17, name: 'Early Spring', category: 'Nature'),
  LightMode(id: 18, name: 'Late Autumn', category: 'Nature'),
  LightMode(id: 19, name: 'Midnight City', category: 'Sky'),
  LightMode(id: 20, name: 'Volcanic Eruption', category: 'Sky'),
  LightMode(id: 21, name: 'Starry Night Sky', category: 'Sky'),
  LightMode(id: 22, name: 'Lightning And Thunder', category: 'Sky'),
  LightMode(id: 23, name: 'Meteor Shower', category: 'Sky'),
  LightMode(id: 24, name: 'Dream Fireworks', category: 'Sky'),
  LightMode(id: 25, name: 'Christmas 1', category: 'Holiday'),
  LightMode(id: 26, name: 'Christmas 2', category: 'Holiday'),
  LightMode(id: 27, name: 'Halloween 1', category: 'Holiday'),
  LightMode(id: 28, name: 'Halloween 2', category: 'Holiday'),
  LightMode(id: 29, name: 'Valentines Day', category: 'Holiday'),
  LightMode(id: 30, name: 'Thanksgiving', category: 'Holiday'),
  LightMode(id: 31, name: 'Mothers Day', category: 'Holiday'),
  LightMode(id: 32, name: 'Forest Day', category: 'Nature'),
  LightMode(id: 33, name: 'Fathers Day', category: 'Holiday'),
  LightMode(id: 34, name: 'New Year', category: 'Holiday'),
  LightMode(id: 35, name: 'Childrens Day', category: 'Holiday'),
  LightMode(id: 36, name: 'Easter', category: 'Holiday'),
  LightMode(id: 37, name: 'Summer Idyll', category: 'Nature'),
  LightMode(id: 38, name: 'Sea Dream', category: 'Nature'),
  LightMode(id: 39, name: 'Love And Dreams', category: 'Mood'),
  LightMode(id: 40, name: 'Spring Fishing', category: 'Nature'),
  LightMode(id: 41, name: 'Neon World', category: 'Mood'),
  LightMode(id: 42, name: 'Dreamland', category: 'Mood'),
  LightMode(id: 43, name: 'Summer Wind', category: 'Nature'),
  LightMode(id: 44, name: 'Planet Journey', category: 'Sky'),
  LightMode(id: 45, name: 'Warning', category: 'Mood'),
  LightMode(id: 46, name: 'Color Collision', category: 'Mood'),
];

List<LightMode> modesFor(ProtocolFamily family) {
  switch (family) {
    case ProtocolFamily.elk:
      return elkModes;
    case ProtocolFamily.triones:
    case ProtocolFamily.magicBlue:
    case ProtocolFamily.magicHome:
      return zenggeModes;
    case ProtocolFamily.mrStar:
      return mrStarModes;
    case ProtocolFamily.lednet:
      return lednetModes;
    case ProtocolFamily.unknown:
      return const [];
  }
}

List<ModeCategory> groupedModesFor(ProtocolFamily family) {
  final grouped = <String, List<LightMode>>{};
  for (final mode in modesFor(family)) {
    grouped.putIfAbsent(mode.category, () => <LightMode>[]).add(mode);
  }
  return [
    for (final entry in grouped.entries) ModeCategory(entry.key, entry.value),
  ];
}
