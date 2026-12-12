# Test the live camera → 3D twin without the bridge

You simulate what the bridge does: put a photo in Supabase Storage, then insert a `camera_frames` row.
Flutter receives it through Realtime and sends it to the 3D twin. This is the same path real photos take.

| File | Photo | Used in step |
|---|---|---|
| `11111111-1111-4111-8111-111111111111.jpg` | dry slope (twin render) | 1, 5 |
| `22222222-2222-4222-8222-222222222222.jpg` | same slope in rain (twin render) | 2 |
| `33333333-3333-4333-8333-333333333333.jpg` | flooded road (real photo) | 3, 7 |
| `44444444-4444-4444-8444-444444444444.jpg` | landslide scar (real photo) | 4 |

## Steps

1. **Check setup.** In Supabase **SQL Editor**, run step 0 of `live_camera_test.sql`. All three checks must be true (or 1). If not, apply `sql/16_live_camera.sql`.
2. **Upload the photos.** In Supabase **Storage → `smartslope-live-camera`**:
   - Create the folder **`smartslope-01`**.
   - Upload the 4 `.jpg` files into it **without renaming them**. The file name must equal the row id.
   - Run the second query of step 0. It should list 4 files.
3. **Open the twin.** Run `flutter run -d chrome`, sign in, open **3D Twin** and make sure **LIVE** is on.
4. **Run the steps.** Run steps 1 → 2 → 3 → 4 → 1 one at a time, and watch the twin after each. The expected result is written under each step.
5. **Run the safety test.** Optionally, run step 7 after step 1.
6. **Clean up.** Run the clean-up `delete`, then delete the 4 files in Storage.

## If the photo does not appear

- **Wait less, or run the step again.** Photos older than 45 s are ignored, and running a step again re-stamps the photo with `now()`.
- **Check the account.** The signed-in account needs read access, which migration 16 gives to all authenticated users.
- **Check the file location.** The file must sit at `smartslope-01/<id>.jpg` in that exact bucket.
- **Check the console.** Open the browser console (F12) for Supabase errors, such as Realtime not enabled or RLS blocking access.

The vision JSON in these steps is a hand-written test label. It shows the pipeline and decision logic work, not that Gemini classified the photo. For the AI part, run the bridge with a `GEMINI_API_KEY`.
