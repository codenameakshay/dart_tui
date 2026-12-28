# Upgrade a project

In a folder with a `pubspec.yaml`, start the full screen:

```sh
pubgrade
```

Select packages with `space`, read what changed with `c`, and press `enter` for
the diff. No file changes before the second `enter`.

## Without the full screen

See the diff first. This changes nothing:

```console
$ pubgrade --safe --dry-run
✓ Looking for newer versions (0.4s)
--- a/pubspec.yaml
+++ b/pubspec.yaml
@@ -3,6 +3,6 @@
   sdk: ^3.5.0
 dependencies:
-  http: ^0.13.5 # the API client
-  path: ^1.8.0
+  http: ^0.13.6 # the API client
+  path: ^1.9.1
 dev_dependencies:
   lints: ^4.0.0
Dry run: nothing was changed.
```

Then upgrade, run your tests, and get your files back when something fails:

```sh
pubgrade --safe --test
```

Read what changed in one package since the version you use:

```sh
pubgrade changelog http
```
