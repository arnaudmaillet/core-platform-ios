import LaunchArguments

/// The launch arguments Notifications reads (#2374): declared here, read
/// through `isPassed` or `value`, never as raw strings.
extension LaunchArgument {
    static let notificationsShowMore = LaunchArgument("-notifications-show-more")
    /// Every row read in place two seconds after the list is on screen
    /// (#2891): the dots go, nothing else moves.
    static let notificationsReadDemo = LaunchArgument("-notifications-read-demo")
    /// The select mode on two seconds after the list is on screen, off two
    /// seconds later (#2891): the circle and the dot column, filmed.
    static let notificationsSelectDemo = LaunchArgument("-notifications-select-demo")
}
