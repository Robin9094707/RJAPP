import AVFoundation
import CoreLocation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MomentCameraView:View {
    /// The chat also takes videos. Nothing of it goes into the photo library.
    var video=false
    let selected:(Result<SelectedMedia,Error>)->Void
    @State private var permitted=false
    @State private var error:String?
    var body:some View {
        Group {
            if permitted { NativeMomentCamera(video:video,selected:selected).ignoresSafeArea() }
            else {
                VStack(spacing:20) {
                    Label(error ?? "Kamera wird vorbereitet …",systemImage:"camera.fill")
                    if error != nil { Button("Schließen") { selected(.failure(CancellationError())) } }
                }
            }
        }.task {
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else { error="Auf diesem Gerät ist keine Kamera verfügbar.";return }
            let allowed=await AVCaptureDevice.requestAccess(for:.video)
            // Asked before the camera opens: a question in the middle of a recording would leave it without sound.
            if allowed,video { _=await AVCaptureDevice.requestAccess(for:.audio);AudioSessionGate.filming=true;AudioSessionGate.settle() }
            permitted=allowed
            if permitted { LocationService.shared.requestPhotoLocation() }
            else { error="Bitte erlaube die Kamera in den iPhone-Einstellungen." }
        }.onDisappear { if video { AudioSessionGate.filming=false;AudioSessionGate.release() } }
    }
}
private struct NativeMomentCamera:UIViewControllerRepresentable {
    let video:Bool
    let selected:(Result<SelectedMedia,Error>)->Void
    func makeCoordinator()->Coordinator { Coordinator(selected) }
    func makeUIViewController(context:Context)->UIImagePickerController {
        let picker=UIImagePickerController();picker.sourceType = .camera
        if video { picker.mediaTypes=[UTType.image.identifier,UTType.movie.identifier];picker.videoQuality = .typeHigh;picker.videoMaximumDuration=600;picker.allowsEditing=false }
        picker.cameraCaptureMode = .photo;picker.delegate=context.coordinator;return picker
    }
    func updateUIViewController(_ uiViewController:UIImagePickerController,context:Context) {}
    final class Coordinator:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let selected:(Result<SelectedMedia,Error>)->Void
        init(_ selected:@escaping(Result<SelectedMedia,Error>)->Void) {self.selected=selected}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController) {selected(.failure(CancellationError()))}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]) {
            if info[.mediaType] as? String==UTType.movie.identifier { film(info[.mediaURL] as? URL);return }
            guard let image=info[.originalImage] as? UIImage,let original=image.jpegData(compressionQuality:0.95) else {selected(.failure(MediaError.unreadable));return}
            do {
                let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".jpg")
                try original.write(to:file,options:.completeFileProtection)
                let point=LocationService.shared.freshPhotoCoordinate
                selected(.success(SelectedMedia(files:[file],mimeTypes:["image/jpeg"],kind:"image",capturedAt:.now,poster:MediaPicker.Coordinator.poster(original),latitude:point?.latitude,longitude:point?.longitude)))
            } catch {selected(.failure(error))}
        }
        /// iOS throws its own file away as soon as the camera closes, so it moves to a place of ours first.
        private func film(_ source:URL?) {
            guard let source else {selected(.failure(MediaError.unreadable));return}
            do {
                let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+(source.pathExtension.isEmpty ? "mov":source.pathExtension.lowercased()))
                do { try FileManager.default.moveItem(at:source,to:file) } catch { try FileManager.default.copyItem(at:source,to:file) }
                selected(.success(SelectedMedia(files:[file],mimeTypes:[file.pathExtension=="mp4" ? "video/mp4":"video/quicktime"],kind:"video",capturedAt:.now,poster:nil)))
            } catch {selected(.failure(error))}
        }
    }
}
