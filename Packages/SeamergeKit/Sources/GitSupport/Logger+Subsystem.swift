import os

extension Logger {
  /// A logger for the part of the app that `category` names, in the subsystem of the app, under
  /// which Console shows the messages of all its parts together.
  init(category: String) {
    self.init(subsystem: "app.eiden.seamerge", category: category)
  }
}
