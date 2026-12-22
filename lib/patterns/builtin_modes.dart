import '../protocol/lamp_models.dart';

const List<LightMode> elkModes = [
  LightMode(id: 0x80, name: 'Red'),
  LightMode(id: 0x81, name: 'Blue'),
  LightMode(id: 0x82, name: 'Green'),
  LightMode(id: 0x83, name: 'Cyan'),
  LightMode(id: 0x84, name: 'Yellow'),
  LightMode(id: 0x85, name: 'Purple'),
  LightMode(id: 0x86, name: 'White'),
  LightMode(id: 0x87, name: 'Jump 3 colors'),
  LightMode(id: 0x88, name: 'Jump 7 colors'),
  LightMode(id: 0x89, name: 'Fade 3 colors'),
  LightMode(id: 0x8A, name: 'Fade 7 colors'),
  LightMode(id: 0x8B, name: 'Breath red'),
  LightMode(id: 0x8C, name: 'Breath green'),
  LightMode(id: 0x8D, name: 'Breath blue'),
  LightMode(id: 0x8E, name: 'Breath yellow'),
  LightMode(id: 0x8F, name: 'Breath cyan'),
  LightMode(id: 0x90, name: 'Breath purple'),
  LightMode(id: 0x91, name: 'Breath white'),
  LightMode(id: 0x92, name: 'Fade red-green'),
  LightMode(id: 0x93, name: 'Fade red-blue'),
  LightMode(id: 0x94, name: 'Fade green-blue'),
  LightMode(id: 0x95, name: 'Strobe 7 colors'),
  LightMode(id: 0x96, name: 'Strobe red'),
  LightMode(id: 0x97, name: 'Strobe green'),
  LightMode(id: 0x98, name: 'Strobe blue'),
  LightMode(id: 0x99, name: 'Strobe yellow'),
  LightMode(id: 0x9A, name: 'Strobe cyan'),
  LightMode(id: 0x9B, name: 'Strobe purple'),
  LightMode(id: 0x9C, name: 'Strobe white'),
];

const List<LightMode> zenggeModes = [
  LightMode(id: 0x25, name: 'Fade 7 colors'),
  LightMode(id: 0x26, name: 'Smooth red'),
  LightMode(id: 0x27, name: 'Smooth green'),
  LightMode(id: 0x28, name: 'Smooth blue'),
  LightMode(id: 0x29, name: 'Smooth yellow'),
  LightMode(id: 0x2A, name: 'Smooth cyan'),
  LightMode(id: 0x2B, name: 'Smooth purple'),
  LightMode(id: 0x2C, name: 'Smooth white'),
  LightMode(id: 0x2D, name: 'Fade red-green'),
  LightMode(id: 0x2E, name: 'Fade red-blue'),
  LightMode(id: 0x2F, name: 'Fade green-blue'),
  LightMode(id: 0x30, name: 'Strobe 7 colors'),
  LightMode(id: 0x31, name: 'Strobe red'),
  LightMode(id: 0x32, name: 'Strobe green'),
  LightMode(id: 0x33, name: 'Strobe blue'),
  LightMode(id: 0x34, name: 'Strobe yellow'),
  LightMode(id: 0x35, name: 'Strobe cyan'),
  LightMode(id: 0x36, name: 'Strobe purple'),
  LightMode(id: 0x37, name: 'Strobe white'),
  LightMode(id: 0x38, name: 'Jump 7 colors'),
];

const List<LightMode> mrStarModes = [
  LightMode(id: 1, name: 'Auto cycle'),
  LightMode(id: 2, name: 'Symphony'),
  LightMode(id: 4, name: 'Color jump'),
  LightMode(id: 7, name: 'Strobe 7 colors'),
  LightMode(id: 10, name: 'Fade 7 colors'),
  LightMode(id: 55, name: 'Running water'),
  LightMode(id: 91, name: 'Running 7 colors'),
];

const List<LightMode> lednetModes = [
  LightMode(id: 1, name: 'Game'),
  LightMode(id: 2, name: 'Party'),
  LightMode(id: 3, name: 'Trend'),
  LightMode(id: 4, name: 'Sports'),
  LightMode(id: 5, name: 'Holiday'),
  LightMode(id: 6, name: 'Dating'),
  LightMode(id: 7, name: 'Meditation'),
  LightMode(id: 8, name: 'Work'),
  LightMode(id: 9, name: 'Birthday'),
  LightMode(id: 10, name: 'Dinner'),
  LightMode(id: 11, name: 'Iceland Blue'),
  LightMode(id: 12, name: 'Glacier Express'),
  LightMode(id: 13, name: 'Firefly Night'),
  LightMode(id: 14, name: 'Green Grass'),
  LightMode(id: 15, name: 'Northern Lights'),
  LightMode(id: 16, name: 'Dream Meteor'),
  LightMode(id: 17, name: 'Early Spring'),
  LightMode(id: 18, name: 'Late Autumn'),
  LightMode(id: 19, name: 'Midnight City'),
  LightMode(id: 20, name: 'Volcanic Eruption'),
  LightMode(id: 21, name: 'Starry Night Sky'),
  LightMode(id: 22, name: 'Lightning And Thunder'),
  LightMode(id: 23, name: 'Meteor Shower'),
  LightMode(id: 24, name: 'Dream Fireworks'),
  LightMode(id: 25, name: 'Christmas 1'),
  LightMode(id: 26, name: 'Christmas 2'),
  LightMode(id: 27, name: 'Halloween 1'),
  LightMode(id: 28, name: 'Halloween 2'),
  LightMode(id: 29, name: 'Valentines Day'),
  LightMode(id: 30, name: 'Thanksgiving'),
  LightMode(id: 31, name: 'Mothers Day'),
  LightMode(id: 32, name: 'Forest Day'),
  LightMode(id: 33, name: 'Fathers Day'),
  LightMode(id: 34, name: 'New Year'),
  LightMode(id: 35, name: 'Childrens Day'),
  LightMode(id: 36, name: 'Easter'),
  LightMode(id: 37, name: 'Summer Idyll'),
  LightMode(id: 38, name: 'Sea Dream'),
  LightMode(id: 39, name: 'Love And Dreams'),
  LightMode(id: 40, name: 'Spring Fishing'),
  LightMode(id: 41, name: 'Neon World'),
  LightMode(id: 42, name: 'Dreamland'),
  LightMode(id: 43, name: 'Summer Wind'),
  LightMode(id: 44, name: 'Planet Journey'),
  LightMode(id: 45, name: 'Warning'),
  LightMode(id: 46, name: 'Color Collision'),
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
