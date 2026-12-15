#include "evac_policy_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace {

enum Act {
	ACT_NONE = 0,
	ACT_RELU = 1,
	ACT_TANH = 2,
};

int parse_act(const Variant &v) {
	String s = String(v);
	if (s == "relu") {
		return ACT_RELU;
	}
	if (s == "tanh") {
		return ACT_TANH;
	}
	return ACT_NONE;
}

inline double apply_act(double v, int act) {
	if (act == ACT_RELU) {
		return v > 0.0 ? v : 0.0;
	}
	if (act == ACT_TANH) {
		return std::tanh(v);
	}
	return v;
}

void read_floats(const Variant &v, std::vector<float> &out) {
	if (v.get_type() != Variant::ARRAY) {
		out.clear();
		return;
	}
	Array a = v;
	out.resize(a.size());
	for (int64_t i = 0; i < a.size(); i++) {
		out[i] = (float)(double)a[i];
	}
}

bool read_matrix(const Variant &v, std::vector<float> &out, int &rows, int &cols) {
	rows = 0;
	cols = 0;
	if (v.get_type() != Variant::ARRAY) {
		return false;
	}
	Array a = v;
	if (a.size() == 0 || a[0].get_type() != Variant::ARRAY) {
		return false;
	}
	rows = (int)a.size();
	cols = (int)((Array)a[0]).size();
	if (cols <= 0) {
		return false;
	}
	out.assign((size_t)rows * cols, 0.0f);
	for (int r = 0; r < rows; r++) {
		if (a[r].get_type() != Variant::ARRAY) {
			return false;
		}
		Array row = a[r];
		if (row.size() != cols) {
			return false;
		}
		for (int c = 0; c < cols; c++) {
			out[(size_t)r * cols + c] = (float)(double)row[c];
		}
	}
	return true;
}

bool read_linear(const Dictionary &d, EvacPolicyNative::Linear &l) {
	if (!read_matrix(d.get("weight", Variant()), l.w, l.out_dim, l.in_dim)) {
		return false;
	}
	read_floats(d.get("bias", Variant()), l.b);
	l.act = parse_act(d.get("activation", ""));
	return (int)l.b.size() == l.out_dim;
}

bool read_conv(const Dictionary &d, EvacPolicyNative::Conv &c) {
	Variant wv = d.get("weight", Variant());
	if (wv.get_type() != Variant::ARRAY) {
		return false;
	}
	Array w3 = wv;
	if (w3.size() == 0 || w3[0].get_type() != Variant::ARRAY) {
		return false;
	}
	c.out_ch = (int)w3.size();
	Array first = w3[0];
	if (first.size() == 0 || first[0].get_type() != Variant::ARRAY) {
		return false;
	}
	c.in_ch = (int)first.size();
	int k_guess = (int)((Array)first[0]).size();
	c.kernel = (int)d.get("kernel", k_guess);
	if (c.kernel <= 0) {
		return false;
	}
	c.w.assign((size_t)c.out_ch * c.in_ch * c.kernel, 0.0f);
	size_t pos = 0;
	for (int o = 0; o < c.out_ch; o++) {
		if (w3[o].get_type() != Variant::ARRAY) {
			return false;
		}
		Array w2 = w3[o];
		if ((int)w2.size() < c.in_ch) {
			return false;
		}
		for (int ic = 0; ic < c.in_ch; ic++) {
			if (w2[ic].get_type() != Variant::ARRAY) {
				return false;
			}
			Array w1 = w2[ic];
			if ((int)w1.size() < c.kernel) {
				return false;
			}
			for (int t = 0; t < c.kernel; t++) {
				c.w[pos++] = (float)(double)w1[t];
			}
		}
	}
	read_floats(d.get("bias", Variant()), c.b);
	c.act = parse_act(d.get("activation", ""));
	return (int)c.b.size() == c.out_ch;
}

void run_linear(const EvacPolicyNative::Linear &l, const float *in, float *out) {
	const float *w = l.w.data();
	for (int o = 0; o < l.out_dim; o++) {
		double sum = l.b[o];
		const float *row = w + (size_t)o * l.in_dim;
		for (int i = 0; i < l.in_dim; i++) {
			sum += (double)row[i] * (double)in[i];
		}
		out[o] = (float)apply_act(sum, l.act);
	}
}

void run_conv(const EvacPolicyNative::Conv &c, const float *in, float *out, int length) {
	int pad = c.kernel / 2;
	for (int o = 0; o < c.out_ch; o++) {
		double bias = c.b[o];
		const float *w_o = c.w.data() + (size_t)o * c.in_ch * c.kernel;
		for (int k = 0; k < length; k++) {
			double sum = bias;
			for (int ic = 0; ic < c.in_ch; ic++) {
				const float *src = in + (size_t)ic * length;
				const float *w = w_o + (size_t)ic * c.kernel;
				for (int t = 0; t < c.kernel; t++) {
					int idx = k + t - pad;
					if (idx < 0) {
						idx += length;
					} else if (idx >= length) {
						idx -= length;
					}
					sum += (double)w[t] * (double)src[idx];
				}
			}
			out[(size_t)o * length + k] = (float)apply_act(sum, c.act);
		}
	}
}

}

void EvacPolicyNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "parsed"), &EvacPolicyNative::setup);
	ClassDB::bind_method(D_METHOD("is_ready"), &EvacPolicyNative::is_ready);
	ClassDB::bind_method(D_METHOD("get_error"), &EvacPolicyNative::get_error);
	ClassDB::bind_method(D_METHOD("get_hidden_size"), &EvacPolicyNative::get_hidden_size);
	ClassDB::bind_method(D_METHOD("get_action_size"), &EvacPolicyNative::get_action_size);
	ClassDB::bind_method(D_METHOD("get_obs_size"), &EvacPolicyNative::get_obs_size);
	ClassDB::bind_method(D_METHOD("step", "obs", "state"), &EvacPolicyNative::step);
	ClassDB::bind_method(D_METHOD("step_batch", "obs_flat", "states_flat", "count"), &EvacPolicyNative::step_batch);
}

bool EvacPolicyNative::setup(const Dictionary &parsed) {
	ready = false;
	error = "";
	if (String(parsed.get("format", "")) != "evac_recurrent_v1") {
		error = "unsupported policy format";
		return false;
	}
	const char *req[] = { "geometry", "entity", "core" };
	for (const char *k : req) {
		if (parsed.get(k, Variant()).get_type() != Variant::DICTIONARY) {
			error = String("missing or invalid key ") + k;
			return false;
		}
	}
	if (parsed.get("actor", Variant()).get_type() != Variant::ARRAY) {
		error = "missing or invalid key actor";
		return false;
	}
	obs_size = (int)parsed.get("obs_size", 269);
	action_size = (int)parsed.get("action_size", 3);
	rays = (int)parsed.get("rays", 24);
	ray_channels = (int)parsed.get("ray_channels", 5);
	entities = (int)parsed.get("entities", 12);
	entity_features = (int)parsed.get("entity_features", 11);
	proprio = (int)parsed.get("proprio", 17);
	hidden_size = (int)parsed.get("hidden_size", 96);
	obs_mean.clear();
	obs_std.clear();
	obs_clip = 10.0;
	if (parsed.get("obs_norm", Variant()).get_type() == Variant::DICTIONARY) {
		Dictionary norm = parsed.get("obs_norm", Dictionary());
		read_floats(norm.get("mean", Array()), obs_mean);
		read_floats(norm.get("std", Array()), obs_std);
		obs_clip = (double)norm.get("clip", 10.0);
	}
	if ((int)obs_mean.size() != obs_size) {
		obs_mean.assign(obs_size, 0.0f);
	}
	if ((int)obs_std.size() != obs_size) {
		obs_std.assign(obs_size, 1.0f);
	}
	if (obs_size <= 0 || rays <= 0 || ray_channels <= 0 || entities < 0 || entity_features <= 0 || proprio < 0 || hidden_size <= 0 || !(obs_clip >= 0.0)) {
		error = "invalid sizes";
		return false;
	}
	Dictionary geo = parsed.get("geometry", Dictionary());
	Variant conv_v = geo.get("conv", Variant());
	if (conv_v.get_type() != Variant::ARRAY) {
		error = "missing geometry conv";
		return false;
	}
	Array convs = conv_v;
	geo_convs.clear();
	for (int64_t i = 0; i < convs.size(); i++) {
		Conv c;
		if (convs[i].get_type() != Variant::DICTIONARY || !read_conv(convs[i], c)) {
			error = "bad conv layer";
			return false;
		}
		geo_convs.push_back(c);
	}
	if (geo.get("linear", Variant()).get_type() != Variant::DICTIONARY || !read_linear(geo.get("linear", Dictionary()), geo_linear)) {
		error = "bad geometry linear";
		return false;
	}
	Dictionary ent = parsed.get("entity", Dictionary());
	Variant phi_v = ent.get("phi", Variant());
	if (phi_v.get_type() != Variant::ARRAY) {
		error = "missing entity phi";
		return false;
	}
	Array phi = phi_v;
	ent_phi.clear();
	for (int64_t i = 0; i < phi.size(); i++) {
		Linear l;
		if (phi[i].get_type() != Variant::DICTIONARY || !read_linear(phi[i], l)) {
			error = "bad entity phi";
			return false;
		}
		ent_phi.push_back(l);
	}
	if (ent.get("rho", Variant()).get_type() != Variant::DICTIONARY || !read_linear(ent.get("rho", Dictionary()), ent_rho)) {
		error = "bad entity rho";
		return false;
	}
	Dictionary core = parsed.get("core", Dictionary());
	core_input_size = (int)core.get("input_size", 145);
	hidden_size = (int)core.get("hidden_size", hidden_size);
	int r = 0;
	int c = 0;
	if (!read_matrix(core.get("weight_ih", Variant()), gru_w_ih, r, c) || r != hidden_size * 3 || c != core_input_size) {
		error = "bad gru weight_ih";
		return false;
	}
	if (!read_matrix(core.get("weight_hh", Variant()), gru_w_hh, r, c) || r != hidden_size * 3 || c != hidden_size) {
		error = "bad gru weight_hh";
		return false;
	}
	read_floats(core.get("bias_ih", Variant()), gru_b_ih);
	read_floats(core.get("bias_hh", Variant()), gru_b_hh);
	if ((int)gru_b_ih.size() != hidden_size * 3 || (int)gru_b_hh.size() != hidden_size * 3) {
		error = "bad gru bias";
		return false;
	}
	Array act_layers = parsed.get("actor", Array());
	actor.clear();
	for (int64_t i = 0; i < act_layers.size(); i++) {
		Linear l;
		if (act_layers[i].get_type() != Variant::DICTIONARY || !read_linear(act_layers[i], l)) {
			error = "bad actor layer";
			return false;
		}
		actor.push_back(l);
	}
	if (actor.empty() || ent_phi.empty()) {
		error = "empty actor or entity encoder";
		return false;
	}
	if (obs_size < rays * ray_channels + entities * entity_features + proprio) {
		error = "obs_size smaller than observation layout";
		return false;
	}
	int prev = ray_channels;
	for (const Conv &cv : geo_convs) {
		if (cv.in_ch != prev || cv.out_ch <= 0 || cv.kernel > rays) {
			error = "conv sizes do not chain";
			return false;
		}
		prev = cv.out_ch;
	}
	prev = entity_features;
	for (const Linear &l : ent_phi) {
		if (l.in_dim != prev) {
			error = "entity sizes do not chain";
			return false;
		}
		prev = l.out_dim;
	}
	prev = hidden_size;
	for (const Linear &l : actor) {
		if (l.in_dim != prev) {
			error = "actor sizes do not chain";
			return false;
		}
		prev = l.out_dim;
	}
	int last_ch = geo_convs.empty() ? ray_channels : geo_convs.back().out_ch;
	int phi_dim = ent_phi.back().out_dim;
	if (geo_linear.in_dim != last_ch * rays || ent_rho.in_dim != phi_dim * 2 || geo_linear.out_dim + ent_rho.out_dim + proprio != core_input_size || actor[0].in_dim != hidden_size) {
		error = "layer sizes do not chain";
		return false;
	}
	int widest = rays * ray_channels;
	for (const Conv &cv : geo_convs) {
		widest = std::max(widest, cv.out_ch * rays);
	}
	x.assign(obs_size, 0.0f);
	buf_a.assign(widest, 0.0f);
	buf_b.assign(widest, 0.0f);
	int tok_w = entity_features;
	for (const Linear &l : ent_phi) {
		tok_w = std::max(tok_w, l.out_dim);
	}
	tok_a.assign(tok_w, 0.0f);
	tok_b.assign(tok_w, 0.0f);
	sum_pool.assign(phi_dim, 0.0f);
	max_pool.assign(phi_dim, 0.0f);
	pooled.assign(phi_dim * 2, 0.0f);
	ent_feat.assign(ent_rho.out_dim, 0.0f);
	geo_feat.assign(geo_linear.out_dim, 0.0f);
	core_in.assign(core_input_size, 0.0f);
	h.assign(hidden_size, 0.0f);
	gi.assign(hidden_size * 3, 0.0f);
	gh.assign(hidden_size * 3, 0.0f);
	int act_w = hidden_size;
	for (const Linear &l : actor) {
		act_w = std::max(act_w, l.out_dim);
	}
	act_a.assign(act_w, 0.0f);
	act_b.assign(act_w, 0.0f);
	action_size = actor.back().out_dim;
	ready = true;
	return true;
}

bool EvacPolicyNative::is_ready() const {
	return ready;
}

String EvacPolicyNative::get_error() const {
	return error;
}

int EvacPolicyNative::get_hidden_size() const {
	return hidden_size;
}

int EvacPolicyNative::get_action_size() const {
	return action_size;
}

int EvacPolicyNative::get_obs_size() const {
	return obs_size;
}

void EvacPolicyNative::run_one(const double *obs, const float *state, int state_size, float *out) {
	for (int i = 0; i < obs_size; i++) {
		double s = obs_std[i];
		double val = (obs[i] - (double)obs_mean[i]) / (s != 0.0 ? s : 1.0);
		x[i] = (float)std::clamp(val, -obs_clip, obs_clip);
	}
	float *cur = buf_a.data();
	float *nxt = buf_b.data();
	for (int c = 0; c < ray_channels; c++) {
		for (int k = 0; k < rays; k++) {
			cur[c * rays + k] = x[k * ray_channels + c];
		}
	}
	for (const Conv &cv : geo_convs) {
		run_conv(cv, cur, nxt, rays);
		std::swap(cur, nxt);
	}
	run_linear(geo_linear, cur, geo_feat.data());

	int ent_offset = rays * ray_channels;
	int phi_dim = ent_phi.back().out_dim;
	std::fill(sum_pool.begin(), sum_pool.end(), 0.0f);
	std::fill(max_pool.begin(), max_pool.end(), -INFINITY);
	int valid = 0;
	for (int j = 0; j < entities; j++) {
		int base = ent_offset + j * entity_features;
		if (obs[base] <= 0.5) {
			continue;
		}
		float *t_in = tok_a.data();
		float *t_out = tok_b.data();
		for (int f = 0; f < entity_features; f++) {
			t_in[f] = x[base + f];
		}
		for (const Linear &l : ent_phi) {
			run_linear(l, t_in, t_out);
			std::swap(t_in, t_out);
		}
		if (valid == 0) {
			for (int i = 0; i < phi_dim; i++) {
				sum_pool[i] = t_in[i];
				max_pool[i] = t_in[i];
			}
		} else {
			for (int i = 0; i < phi_dim; i++) {
				sum_pool[i] = (float)((double)sum_pool[i] + (double)t_in[i]);
				if (t_in[i] > max_pool[i]) {
					max_pool[i] = t_in[i];
				}
			}
		}
		valid++;
	}
	if (valid == 0) {
		std::fill(pooled.begin(), pooled.end(), 0.0f);
	} else {
		double inv = 1.0 / (double)valid;
		for (int i = 0; i < phi_dim; i++) {
			pooled[i] = (float)((double)sum_pool[i] * inv);
			pooled[phi_dim + i] = max_pool[i];
		}
	}
	run_linear(ent_rho, pooled.data(), ent_feat.data());

	int proprio_offset = ent_offset + entities * entity_features;
	int cursor = 0;
	for (float v : geo_feat) {
		core_in[cursor++] = v;
	}
	for (float v : ent_feat) {
		core_in[cursor++] = v;
	}
	for (int i = 0; i < proprio; i++) {
		core_in[cursor++] = x[proprio_offset + i];
	}

	if (state != nullptr && state_size == hidden_size) {
		std::copy(state, state + hidden_size, h.begin());
	} else {
		std::fill(h.begin(), h.end(), 0.0f);
	}
	int gates = hidden_size * 3;
	for (int g = 0; g < gates; g++) {
		double si = gru_b_ih[g];
		const float *wi = gru_w_ih.data() + (size_t)g * core_input_size;
		for (int i = 0; i < core_input_size; i++) {
			si += (double)wi[i] * (double)core_in[i];
		}
		gi[g] = (float)si;
		double sh = gru_b_hh[g];
		const float *wh = gru_w_hh.data() + (size_t)g * hidden_size;
		for (int i = 0; i < hidden_size; i++) {
			sh += (double)wh[i] * (double)h[i];
		}
		gh[g] = (float)sh;
	}
	float *h_next = out + action_size;
	int h2 = hidden_size * 2;
	for (int i = 0; i < hidden_size; i++) {
		double rg = 1.0 / (1.0 + std::exp(-((double)gi[i] + (double)gh[i])));
		double zg = 1.0 / (1.0 + std::exp(-((double)gi[hidden_size + i] + (double)gh[hidden_size + i])));
		double ng = std::tanh((double)gi[h2 + i] + rg * (double)gh[h2 + i]);
		h_next[i] = (float)((1.0 - zg) * ng + zg * (double)h[i]);
	}
	const float *a_in = h_next;
	float *a_out = act_a.data();
	float *a_spare = act_b.data();
	for (const Linear &l : actor) {
		run_linear(l, a_in, a_out);
		a_in = a_out;
		std::swap(a_out, a_spare);
	}
	for (int i = 0; i < action_size; i++) {
		out[i] = std::clamp(a_in[i], -1.0f, 1.0f);
	}
}

PackedFloat32Array EvacPolicyNative::step(const PackedFloat64Array &obs, const PackedFloat32Array &state) {
	PackedFloat32Array out;
	if (!ready || obs.size() < obs_size) {
		return out;
	}
	out.resize(action_size + hidden_size);
	run_one(obs.ptr(), state.ptr(), (int)state.size(), out.ptrw());
	return out;
}

PackedFloat32Array EvacPolicyNative::step_batch(const PackedFloat64Array &obs_flat, const PackedFloat32Array &states_flat, int count) {
	PackedFloat32Array out;
	if (!ready || count <= 0 || obs_flat.size() < (int64_t)count * obs_size) {
		return out;
	}
	bool has_states = states_flat.size() >= (int64_t)count * hidden_size;
	int stride = action_size + hidden_size;
	out.resize((int64_t)count * stride);
	const double *o = obs_flat.ptr();
	const float *s = has_states ? states_flat.ptr() : nullptr;
	float *dst = out.ptrw();
	for (int n = 0; n < count; n++) {
		run_one(o + (size_t)n * obs_size, has_states ? s + (size_t)n * hidden_size : nullptr, has_states ? hidden_size : 0, dst + (size_t)n * stride);
	}
	return out;
}
