graph layers {
    layer all { *; }
}

graph spaces {
    space api: native { paste; }

    app rustypaste { run api; }
}
