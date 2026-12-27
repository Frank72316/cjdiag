package cjdiag

/** A fresh, small set of API signatures for SDK 1.0.5. IDs identify individual overloads. */
public func starterCatalog(): Array<ApiEntry> {
    [
        ApiEntry("Array.size", "Array", "prop size: Int64"),
        ApiEntry("Array.first", "Array", "prop first: Option<T>"),
        ApiEntry("Array.last", "Array", "prop last: Option<T>"),
        ApiEntry("Array.get", "Array", "func get(index: Int64): Option<T>"),
        ApiEntry("Array.slice", "Array", "func slice(start: Int64, len: Int64): Array<T>"),
        ApiEntry("Array.splitAt", "Array", "func splitAt(mid: Int64): (Array<T>, Array<T>)"),
        ApiEntry("Array.concat", "Array", "func concat(other: Array<T>): Array<T>"),
        ApiEntry("Array.copyTo", "Array", "func copyTo(dst: Array<T>): Unit"),
        ApiEntry("Array.copyTo.range", "Array",
            "func copyTo(dst: Array<T>, srcStart: Int64, dstStart: Int64, copyLen: Int64): Unit"),

        ApiEntry("String.size", "String", "prop size: Int64"),
        ApiEntry("String.contains", "String", "func contains(str: String): Bool"),
        ApiEntry("String.indexOf.byte", "String", "func indexOf(b: Byte): Option<Int64>"),
        ApiEntry("String.indexOf.byteFrom", "String", "func indexOf(b: Byte, fromIndex: Int64): Option<Int64>"),
        ApiEntry("String.indexOf.text", "String", "func indexOf(str: String): Option<Int64>"),
        ApiEntry("String.indexOf.textFrom", "String", "func indexOf(str: String, fromIndex: Int64): Option<Int64>"),
        ApiEntry("String.split", "String", "func split(str: String, removeEmpty!: Bool = false): Array<String>"),
        ApiEntry("String.split.limit", "String",
            "func split(str: String, maxSplits: Int64, removeEmpty!: Bool = false): Array<String>"),
        ApiEntry("String.join", "String",
            "static func join(strArray: Array<String>, delimiter!: String = String.empty): String"),

        ApiEntry("ArrayList.size", "ArrayList", "prop size: Int64"),
        ApiEntry("ArrayList.get", "ArrayList", "func get(index: Int64): ?T"),
        ApiEntry("ArrayList.slice", "ArrayList", "func slice(range: Range<Int64>): ArrayList<T>"),
        ApiEntry("ArrayList.add", "ArrayList", "func add(element: T): Unit"),
        ApiEntry("ArrayList.add.all", "ArrayList", "func add(all!: Collection<T>): Unit"),
        ApiEntry("ArrayList.add.at", "ArrayList", "func add(element: T, at!: Int64): Unit"),
        ApiEntry("ArrayList.add.allAt", "ArrayList", "func add(all!: Collection<T>, at!: Int64): Unit"),
        ApiEntry("ArrayList.remove.at", "ArrayList", "func remove(at!: Int64): T"),
        ApiEntry("ArrayList.remove.range", "ArrayList", "func remove(range: Range<Int64>): Unit"),

        ApiEntry("HashMap.size", "HashMap", "prop size: Int64"),
        ApiEntry("HashMap.get", "HashMap", "func get(key: K): ?V"),
        ApiEntry("HashMap.add", "HashMap", "func add(key: K, value: V): Option<V>"),
        ApiEntry("HashMap.add.all", "HashMap", "func add(all!: Collection<(K, V)>): Unit"),
        ApiEntry("HashMap.contains", "HashMap", "func contains(key: K): Bool"),
        ApiEntry("HashMap.contains.all", "HashMap", "func contains(all!: Collection<K>): Bool"),
        ApiEntry("HashMap.remove", "HashMap", "func remove(key: K): Option<V>"),
        ApiEntry("HashMap.remove.all", "HashMap", "func remove(all!: Collection<K>): Unit"),

        ApiEntry("HashSet.size", "HashSet", "prop size: Int64"),
        ApiEntry("HashSet.add", "HashSet", "func add(element: T): Bool"),
        ApiEntry("HashSet.add.all", "HashSet", "func add(all!: Collection<T>): Unit"),
        ApiEntry("HashSet.contains", "HashSet", "func contains(element: T): Bool"),
        ApiEntry("HashSet.contains.all", "HashSet", "func contains(all!: Collection<T>): Bool"),
        ApiEntry("HashSet.remove", "HashSet", "func remove(element: T): Bool"),
        ApiEntry("HashSet.remove.all", "HashSet", "func remove(all!: Collection<T>): Unit"),
        ApiEntry("HashSet.retain", "HashSet", "func retain(all!: Set<T>): Unit")
    ]
}
