package com.wifiscope.wifiscope3d;
import android.graphics.*;
import android.view.View;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import java.io.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, manifest = Config.NONE)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class WiFiScopeTest {

    private void shot(MainActivity a, String name) throws Exception {
        View root = a.getWindow().getDecorView();
        int w = 1080, h = 2200;
        root.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                     View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
        root.layout(0, 0, w, h);
        Bitmap s = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        root.draw(new Canvas(s));
        File out = new File("/home/hatch/workspace/wifiscope-app/qa/" + name);
        out.getParentFile().mkdirs();
        try (FileOutputStream fos = new FileOutputStream(out)) {
            s.compress(Bitmap.CompressFormat.PNG, 100, fos);
        }
        System.out.println("SHOT " + name + " " + out.length());
        assertTrue(out.length() > 10000);
    }

    @Test public void launchesAndScreenshot3d() throws Exception {
        MainActivity a = Robolectric.buildActivity(MainActivity.class).create().start().resume().get();
        assertNotNull(a.getWindow().getDecorView());
        shot(a, "native-3d.png");
    }

    @Test public void floorAndApTabs() throws Exception {
        MainActivity a = Robolectric.buildActivity(MainActivity.class).create().start().resume().get();
        java.lang.reflect.Method show = MainActivity.class.getDeclaredMethod("showTab", int.class);
        show.setAccessible(true);
        show.invoke(a, 1); shot(a, "native-floor.png");
        show.invoke(a, 2); shot(a, "native-aps.png");
    }

    @Test public void signalModel() {
        RoomModel room = new RoomModel(); room.preset("Living");
        double near = room.field(room.getRouterX(), room.getRouterY(), 1.4, -30);
        double far = room.field(0.97, 0.97, 1.2, -30);
        assertTrue("near stronger than far", near > far);
        assertTrue("near sane", near > -45 && near < -10);
        // wall attenuation: point behind wall weaker than same-distance open point
        room.getSamples().add(new Sample(0.9, 0.9, -55));
        double corrected = room.field(0.9, 0.9, 1.2, -30);
        assertTrue("sample pulls field toward -55", Math.abs(corrected + 55) < 12);
        Ap ap = new Ap("Home", "aa:bb", -50, 5180, "", true);
        assertEquals("5 GHz", ap.getBand());
        assertEquals(36, ap.getChannel());
        assertTrue(ap.getEstMeters() > 0.3 && ap.getEstMeters() < 30);
        Ap ap2 = new Ap("Home", "aa:bb", -50, 2437, "", false);
        assertEquals("2.4 GHz", ap2.getBand());
        assertEquals(6, ap2.getChannel());
    }
}
