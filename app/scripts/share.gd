class_name Share
extends RefCounted
## Android share sheet for an exported video (TikTok, Reels, Shorts...), with no plugin: Godot's
## AndroidRuntime singleton gives the activity and JavaClassWrapper calls the Android APIs.
## The video must be in the gallery (Movies/LeagueGameSim, see export.gd): the share goes through
## its MediaStore content:// address, which other apps may read.
## Every function returns false / does nothing when it can't, so callers keep their fallback.


## Asks the media scanner to index a file just written to the gallery, so it gets a MediaStore
## entry (and shows up in the gallery) right away.
static func scan(path: String) -> void:
	var activity = _activity()
	if activity == null or path == "":
		return
	var scanner = JavaClassWrapper.wrap("android.media.MediaScannerConnection")
	if scanner == null:
		return
	scanner.scanFile(activity, PackedStringArray([path]), PackedStringArray(["video/mp4"]), null)


## Opens the system share sheet with the video and the caption. False when it could not.
static func video(path: String, caption: String) -> bool:
	var activity = _activity()
	if activity == null or path == "":
		return false
	var uri = _content_uri(activity, path)
	if uri == null:
		scan(path)  # not indexed yet: index it so the next tap works
		return false
	var intent_class = JavaClassWrapper.wrap("android.content.Intent")
	if intent_class == null:
		return false
	var send = intent_class.Intent(intent_class.ACTION_SEND)
	if send == null:
		return false
	send.setType("video/mp4")
	send.putExtra(intent_class.EXTRA_STREAM, uri)
	send.putExtra(intent_class.EXTRA_TEXT, caption)
	send.addFlags(intent_class.FLAG_GRANT_READ_URI_PERMISSION)
	var chooser = intent_class.createChooser(send, "Compartilhar vídeo")
	if chooser == null:
		return false
	chooser.addFlags(intent_class.FLAG_GRANT_READ_URI_PERMISSION)
	activity.startActivity(chooser)
	return true


static func _activity():
	if OS.get_name() != "Android" or not Engine.has_singleton("AndroidRuntime"):
		return null
	var runtime = Engine.get_singleton("AndroidRuntime")
	return runtime.getActivity() if runtime != null else null


## content://media/external/video/media/<id> for a file in shared storage, or null.
static func _content_uri(activity, path: String):
	var media = JavaClassWrapper.wrap("android.provider.MediaStore$Video$Media")
	var uris = JavaClassWrapper.wrap("android.content.ContentUris")
	if media == null or uris == null:
		return null
	var external = media.EXTERNAL_CONTENT_URI
	var resolver = activity.getContentResolver()
	if external == null or resolver == null:
		return null
	var cursor = resolver.query(external, PackedStringArray(["_id"]), "_data=?", PackedStringArray([path]), null)
	if cursor == null:
		return null
	var id := -1
	if cursor.moveToFirst():
		id = int(cursor.getLong(0))
	cursor.close()
	if id < 0:
		return null
	return uris.withAppendedId(external, id)
