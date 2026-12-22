// The PriorityKit SDK.
// `import ForemostSDK` gives every part: the core (PriorityKit: feed, done file, calendar requests, rules), links (ForemostLinks) and
// two-way hand-offs and pings (ForemostTwoWay), also under the name `Foremost` (Foremost.writeFeed, Foremost.ping ...).
// An app that needs less adds only PriorityKit, plus ForemostLinks or ForemostTwoWay. Apps that `import PriorityKit` keep working.
@_exported import PriorityKit
@_exported import ForemostLinks
@_exported import ForemostTwoWay

public typealias Foremost = PriorityKit
