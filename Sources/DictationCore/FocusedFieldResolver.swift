/// Accessibility trees may not exist until assistive support is explicitly enabled.
public enum FocusedFieldResolver {
    public static func resolve<Field>(query: () -> Field?, enableAccessibility: () -> Void) -> Field? {
        if let field = query() { return field }
        enableAccessibility()
        return query()
    }
}
