package com.vispec.sdkdemo;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

final class WavelengthProfiles {
    private final JSONObject profiles;

    WavelengthProfiles(Context context) {
        profiles = load(context);
    }

    private static JSONObject load(Context context) {
        try (InputStream input = context.getAssets().open("wavelength_profiles.json");
             ByteArrayOutputStream bytes = new ByteArrayOutputStream()) {
            byte[] block = new byte[1024];
            int count;
            while ((count = input.read(block)) != -1) {
                bytes.write(block, 0, count);
            }
            return new JSONObject(new String(bytes.toByteArray(), StandardCharsets.UTF_8));
        } catch (IOException | JSONException exception) {
            return new JSONObject();
        }
    }

    String chipFor(String productModel) {
        JSONObject productModels = profiles.optJSONObject("productModels");
        Object chip = productModels == null ? null : productModels.opt(productModel);
        return chip instanceof String ? (String) chip : "";
    }

    List<String> wavelengths(String chip) {
        JSONObject chips = profiles.optJSONObject("chips");
        JSONObject profile = chips == null ? null : chips.optJSONObject(chip);
        if (profile == null || !Boolean.FALSE.equals(profile.opt("placeholder"))) {
            return null;
        }

        JSONArray items = profile.optJSONArray("wavelengths");
        if (items == null || items.length() == 0
                || items.length() > VispekPackets.MAX_SAMPLE_RECORDS * 2 || items.length() % 2 != 0) {
            return null;
        }

        List<String> values = new ArrayList<>(items.length());
        for (int index = 0; index < items.length(); index++) {
            Object item = items.opt(index);
            if (!(item instanceof Number)) {
                return null;
            }
            double wavelength = ((Number) item).doubleValue();
            if (!(wavelength > 0) || Double.isInfinite(wavelength)) {
                return null;
            }
            values.add(item.toString());
        }
        return values;
    }
}
