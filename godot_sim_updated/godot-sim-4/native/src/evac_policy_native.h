#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

#include <vector>

namespace godot {

class EvacPolicyNative : public RefCounted {
	GDCLASS(EvacPolicyNative, RefCounted)

public:
	struct Linear {
		std::vector<float> w;
		std::vector<float> b;
		int out_dim = 0;
		int in_dim = 0;
		int act = 0;
	};
	struct Conv {
		std::vector<float> w;
		std::vector<float> b;
		int out_ch = 0;
		int in_ch = 0;
		int kernel = 0;
		int act = 0;
	};

private:
	bool ready = false;
	String error;
	int obs_size = 269;
	int action_size = 3;
	int rays = 24;
	int ray_channels = 5;
	int entities = 12;
	int entity_features = 11;
	int proprio = 17;
	int hidden_size = 96;
	int core_input_size = 145;
	double obs_clip = 10.0;
	std::vector<float> obs_mean;
	std::vector<float> obs_std;
	std::vector<Conv> geo_convs;
	Linear geo_linear;
	std::vector<Linear> ent_phi;
	Linear ent_rho;
	std::vector<float> gru_w_ih;
	std::vector<float> gru_w_hh;
	std::vector<float> gru_b_ih;
	std::vector<float> gru_b_hh;
	std::vector<Linear> actor;

	std::vector<float> x;
	std::vector<float> buf_a;
	std::vector<float> buf_b;
	std::vector<float> tok_a;
	std::vector<float> tok_b;
	std::vector<float> sum_pool;
	std::vector<float> max_pool;
	std::vector<float> pooled;
	std::vector<float> ent_feat;
	std::vector<float> geo_feat;
	std::vector<float> core_in;
	std::vector<float> h;
	std::vector<float> gi;
	std::vector<float> gh;
	std::vector<float> act_a;
	std::vector<float> act_b;

	void run_one(const double *obs, const float *state, int state_size, float *out);

protected:
	static void _bind_methods();

public:
	bool setup(const Dictionary &parsed);
	bool is_ready() const;
	String get_error() const;
	int get_hidden_size() const;
	int get_action_size() const;
	int get_obs_size() const;
	PackedFloat32Array step(const PackedFloat64Array &obs, const PackedFloat32Array &state);
	PackedFloat32Array step_batch(const PackedFloat64Array &obs_flat, const PackedFloat32Array &states_flat, int count);
};

}
